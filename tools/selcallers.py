"""Call sites of ObjC selectors / imported classes / imported symbols in an arm64 Mach-O, with annotated
disassembly. Needs numpy + capstone (local analysis tool, not used by CI).

  selcallers.py <macho> <selector>...           callers: `bl` to the objc_msgSend$sel stub (ObjC, clang) and
                                                adrp+ldr of the __objc_selrefs slot (Swift), with the function start
  selcallers.py <macho> --class <Class>...      code that loads _OBJC_CLASS_$_<Class> (GOT / classrefs slot)
  selcallers.py <macho> --imp <symbol>...       code that loads or calls an imported symbol
  selcallers.py <macho> --dis <addr>[-<end>] [--max N]
                                                annotated disassembly of the function containing addr (or a range):
                                                import names for stubs / GOT loads, selectors, C strings, class names
  selcallers.py <macho> --to <addr>...          callers of a local function (bl / b, one trampoline level, address taken)
  selcallers.py <macho> --sum <addr>...         the same, reduced to the lines that name an import, selector, string or class
  add --ctx N to the first three to print N instructions around every hit."""
import sys, struct, bisect, os
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from objc_gap import MachO

class Bin(MachO):
    def __init__(self, path):
        super().__init__(path)
        b = self.b
        self.text = self.sects['__text'][0]
        a, sz, fo, _ = self.text
        self.ins = np.frombuffer(b, dtype='<u4', count=sz // 4, offset=fo)
        self.pcs = a + np.arange(len(self.ins), dtype=np.int64) * 4
        self.fstarts = self._function_starts()
        self.stub = {}       # stub vmaddr -> import name
        for a, sz, fo, _ in self.sects.get('__stubs', []):
            for k in range(0, sz, 12):
                t = self._adrp_ldr(a + k, fo + k)
                if t in self.binds: self.stub[a + k] = self.binds[t][0]
        self.ostub = {}      # objc stub vmaddr -> selector
        for a, sz, fo, _ in self.sects.get('__objc_stubs', []):
            # ld's compact entries are adrp x1, ldr x1,[x1,...], b objc_msgSend.
            # Section size alone is ambiguous (many 32-byte sections also divide by 12).
            compact = sz % 12 == 0 and all(
                adrp & 0x9f00001f == 0x90000001 and ldr & 0xffc003ff == 0xf9400021
                and branch & 0xfc000000 == 0x14000000
                for adrp, ldr, branch in struct.iter_unpack('<III', b[fo:fo+sz]))
            for k in range(0, sz, 12 if compact else 32):
                t = self._adrp_ldr(a + k, fo + k); s = self.tgt(t) if t else None
                if s: self.ostub[a + k] = self.cstr(s)
        self.selslot = {va: s for s, va in self.selrefs().items()}
        self._adrp = None
        # branch islands: a `b` in __text whose target is a stub (far calls go through them)
        ins, pcs = self.ins, self.pcs
        isb = (ins & 0xFC000000) == 0x14000000
        imm = (ins & 0x03FFFFFF).astype(np.int64); imm = np.where(imm & 0x02000000, imm - 0x04000000, imm)
        tg = pcs + imm * 4
        self.island = {}
        for name, table in (('__stubs', self.stub), ('__objc_stubs', self.ostub)):
            for a, sz, fo, _ in self.sects.get(name, []):
                m = isb & (tg >= a) & (tg < a + sz)
                for pc, t in zip(pcs[m].tolist(), tg[m].tolist()):
                    if t in table: self.island[pc] = (name == '__objc_stubs', table[t])
    def _adrp_ldr(self, va, fo):
        a, l = struct.unpack_from('<II', self.b, fo)
        if (a & 0x9f000000) != 0x90000000: return None
        pg = (((a >> 5) & 0x7ffff) << 2) | ((a >> 29) & 3)
        if pg & (1 << 20): pg -= 1 << 21
        return (va & ~0xfff) + (pg << 12) + ((l >> 10) & 0xfff) * 8
    def _function_starts(self):
        b = self.b; off = 32; out = []
        for _ in range(self.u32(16)):
            c, s = struct.unpack_from('<II', b, off)
            if c == 0x26:
                o, sz = struct.unpack_from('<II', b, off + 8); end = o + sz; a = self.base
                while o < end:
                    r = sh = 0
                    while True:
                        x = b[o]; o += 1; r |= (x & 0x7f) << sh; sh += 7
                        if not x & 0x80: break
                    if not r: break
                    a += r; out.append(a)
            off += s
        return out
    def func(self, va):
        i = bisect.bisect_right(self.fstarts, va) - 1
        return self.fstarts[i] if i >= 0 else None
    def func_end(self, va):
        i = bisect.bisect_right(self.fstarts, va)
        return self.fstarts[i] if i < len(self.fstarts) else self.text[0] + self.text[1]
    def secof(self, va):
        for sn, lst in self.sects.items():
            for a, sz, fo, seg in lst:
                if a <= va < a + sz: return sn
        return None
    def adrp_pairs(self, span=40):
        """(pc, target) of every ldr/add that uses a page register set by an adrp at most `span` instructions earlier.
        The register is followed until something overwrites it; calls only kill x0-x17 (a page kept in x19-x28
        survives them), `ret` ends the scan."""
        if self._adrp is None:
            ins, pcs = self.ins, self.pcs
            idx = np.nonzero(((ins & 0x9F000000) == 0x90000000)[:-span])[0]
            x = ins[idx].astype(np.int64); rd = x & 31
            pimm = (((x >> 5) & 0x7ffff) << 2) | ((x >> 29) & 3)
            pimm = np.where(pimm & (1 << 20), pimm - (1 << 21), pimm)
            page = (pcs[idx] & ~0xfff) + (pimm << 12)
            P = []; T = []
            alive = np.ones(len(idx), dtype=bool)
            for k in range(1, span + 1):
                l = ins[idx + k].astype(np.int64); rn = (l >> 5) & 31; rt = l & 31
                ldr = alive & ((l & 0xFFC00000) == 0xF9400000) & (rn == rd)
                add = alive & ((l & 0xFFC00000) == 0x91000000) & (rn == rd)
                P.append(pcs[idx + k][ldr]); T.append((page + ((l >> 10) & 0xfff) * 8)[ldr])
                P.append(pcs[idx + k][add]); T.append((page + ((l >> 10) & 0xfff))[add])
                ls = (l & 0x0A000000) == 0x08000000                       # loads and stores
                gpr = ((l >> 26) & 1) == 0
                pair = ls & ((l & 0x3A000000) == 0x28000000)
                pload = pair & gpr & (((l >> 22) & 1) == 1)
                l111 = ls & ~pair & ((l & 0x38000000) == 0x38000000) & gpr & (((l >> 22) & 3) != 0)
                lit = ls & ((l & 0x3B000000) == 0x18000000) & gpr
                dp = ((l & 0x1C000000) == 0x10000000) | ((l & 0x0E000000) == 0x0A000000)   # data processing imm / reg
                wr = ((l111 | lit | pload | dp) & (rt == rd)) | (pload & (((l >> 10) & 31) == rd))
                call = ((l & 0xFC000000) == 0x94000000) | ((l & 0xFFFFFC1F) == 0xD63F0000)
                alive &= ~(wr | (call & (rd < 18)) | ((l & 0xFFFFFC1F) == 0xD65F0000))
            self._adrp = (np.concatenate(P), np.concatenate(T))
        return self._adrp
    def loads(self, slot):
        pc, tg = self.adrp_pairs()
        return sorted(set(int(v) for v in pc[tg == slot]))
    def calls(self, targets):
        ins, pcs = self.ins, self.pcs
        isb = (ins & 0x7C000000) == 0x14000000          # b / bl
        imm = (ins & 0x03FFFFFF).astype(np.int64); imm = np.where(imm & 0x02000000, imm - 0x04000000, imm)
        tg = pcs + imm * 4
        return sorted(int(v) for v in pcs[isb & np.isin(tg, np.array(list(targets), dtype=np.int64))] if int(v) not in self.island)
    def describe(self, t):
        """what lives at vmaddr t"""
        sn = self.secof(t)
        if sn is None: return ''
        if t in self.binds: return '%s -> %s%s' % (sn, self.binds[t][0], ' (weak)' if self.binds[t][1] else '')
        if sn == '__objc_selrefs': return 'SEL ' + str(self.selslot.get(t))
        if sn in ('__cstring', '__objc_methname', '__objc_classname', '__swift5_reflstr', '__objc_methtype', '__swift5_typeref'): return '%s "%s"' % (sn, (self.cstr(t) or '')[:100])
        if sn == '__objc_data':
            try: return 'class ' + self.class_name(t)
            except Exception: return sn
        if sn in ('__objc_classrefs', '__objc_superrefs'):
            p = self.ptr(t)
            if p and p[0] == 'ptr': return sn + ' ' + self.class_name(p[1])
        if sn == '__cfstring':
            p = self.tgt(t + 16); return 'CFSTR "%s"' % ((self.cstr(p) or '')[:100] if p else '')
        return sn
    def summary(self, start, end, mark=()):
        import io, contextlib, re
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf): self.dis(start, end, mark)
        out = []
        for l in buf.getvalue().split('\n'):
            if ';' not in l: continue
            note = l.split(';', 1)[1].strip(); pc = l[2:].split()[0]
            if re.match(r'^(sub_[0-9a-f]+|0x[0-9a-f]+ (__text|__const|__data|__bss|__common)?)$', note) and not l.startswith('>>'): continue
            if re.match(r'^_(swift_(retain|release|bridgeObject(Retain|Release)|unknownObject(Retain|Release))|objc_(retain|release|autorelease|retainAutoreleasedReturnValue|retainAutoreleaseReturnValue|autoreleaseReturnValue))(_x\d+)?$', note): continue
            note = re.sub(r'^0x[0-9a-f]+ ', '', note)
            out.append(('>>' if l.startswith('>>') else '  ') + pc + ' ' + note)
        print('\n'.join(out))
    def dis(self, start, end, mark=()):
        from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM
        import re
        md = Cs(CS_ARCH_ARM64, CS_MODE_ARM); reg = {}
        code = self.b[self.v2o(start):self.v2o(start) + (end - start)]
        for i in md.disasm(code, start):
            e = ''
            if i.mnemonic == 'adrp':
                r, v = i.op_str.split(', '); reg[r] = int(v[1:], 16)
            else:
                m = re.search(r'(x\d+), #(0x[0-9a-f]+|\d+)\]?!?$', i.op_str) or re.search(r'\[(x\d+)\]$', i.op_str)
                if i.mnemonic in ('add', 'ldr', 'ldrsw', 'ldrb', 'ldrh', 'str', 'ldp', 'ldur') and m and m.group(1) in reg:
                    t = reg[m.group(1)] + (int(m.group(2), 0) if m.lastindex and m.lastindex > 1 else 0)
                    e = '; %#x %s' % (t, self.describe(t))
                if i.mnemonic in ('bl', 'b') and i.op_str.startswith('#'):
                    t = int(i.op_str[1:], 16)
                    if t in self.stub: e = '; ' + self.stub[t]
                    elif t in self.ostub: e = '; objc_msgSend$' + self.ostub[t]
                    elif t in self.island: e = '; ' + ('objc_msgSend$' if self.island[t][0] else '') + self.island[t][1]
                    elif i.mnemonic == 'bl' or not (start <= t < end): e = '; sub_%x' % t
                d = i.op_str.split(', ')[0]
                if i.mnemonic not in ('str', 'stp', 'cmp', 'cbz', 'cbnz', 'tbz', 'tbnz', 'b', 'bl') and d in reg and i.mnemonic != 'add': reg.pop(d, None)
                if i.mnemonic == 'add' and d in reg and not e: reg.pop(d, None)
                if i.mnemonic in ('bl', 'blr'):
                    for k in list(reg):
                        if int(k[1:]) < 18: reg.pop(k)
            print('%s%#x  %-7s %s %s' % ('>>' if i.address in mark else '  ', i.address, i.mnemonic, i.op_str, e))

def report(B, title, hits, ctx):
    by = {}
    for h in hits: by.setdefault(B.func(h), []).append(h)
    print('%s: %d site(s) in %d function(s)' % (title, len(hits), len(by)))
    for f, hs in sorted(by.items(), key=lambda x: x[0] or 0):
        print('   func %#x: %s' % (f or 0, ' '.join(hex(h) for h in hs[:12]) + (' ...' if len(hs) > 12 else '')))
        if ctx:
            for h in hs[:4]: B.dis(max(f or h, h - ctx * 4), min(B.func_end(h), h + ctx * 4 + 4), mark=(h,)); print()

if __name__ == '__main__':
    av = sys.argv[1:]
    def opt(name, default=None):
        if name in av:
            i = av.index(name); v = av[i + 1]; del av[i:i + 2]; return v
        return default
    ctx = int(opt('--ctx', '0')); mx = int(opt('--max', '400'))
    mode = 'sel'
    for k in ('--class', '--imp', '--dis', '--sum', '--to'):
        if k in av: mode = k[2:]; av.remove(k)
    if len(av) < 2: sys.exit(__doc__)
    B = Bin(av[0])
    if mode in ('dis', 'sum'):
        for r in av[1:]:
            if '-' in r: a, e = (int(x, 16) for x in r.split('-'))
            else:
                x = int(r, 16); a = B.func(x); e = min(B.func_end(x), a + mx * 4)
            print('--- %#x-%#x%s' % (a, e, '' if '-' in r or e == B.func_end(int(r, 16)) else ' (truncated, function ends at %#x)' % B.func_end(int(r, 16))))
            (B.dis if mode == 'dis' else B.summary)(a, e, mark=(int(r.split('-')[0], 16),))
    elif mode == 'to':
        ins, pcs = B.ins, B.pcs
        isb = (ins & 0x7C000000) == 0x14000000
        imm = (ins & 0x03FFFFFF).astype(np.int64); imm = np.where(imm & 0x02000000, imm - 0x04000000, imm)
        tg = pcs + imm * 4
        for r in av[1:]:
            t = int(r, 16)
            direct = [int(v) for v in pcs[isb & (tg == t)]]
            # callers that go through a lone `b <t>` trampoline, and code that takes the address (adrp+add)
            tramp = [h for h in direct if (int(ins[(h - B.text[0]) // 4]) & 0xFC000000) == 0x14000000 and B.func(h) != B.func(t)]
            hits = set(direct)
            for h in tramp: hits |= set(int(v) for v in pcs[isb & (tg == h)])
            hits |= set(B.loads(t))
            report(B, 'to %#x (direct %d, via trampoline/address %d)' % (t, len(direct), len(hits) - len(direct)), sorted(hits), ctx)
    elif mode == 'sel':
        inv = {}
        for va, s in B.ostub.items(): inv.setdefault(s, []).append(va)
        sr = B.selrefs()
        for s in av[1:]:
            tg = list(inv.get(s, [])) + [pc for pc, (o, n) in B.island.items() if o and n == s]
            hits = B.calls(tg) if tg else []
            if s in sr: hits += B.loads(sr[s])
            report(B, s + ('' if s in sr else ' (no selref)'), sorted(hits), ctx)
    else:
        for n in av[1:]:
            names = ['_OBJC_CLASS_$_' + n, '_OBJC_METACLASS_$_' + n] if mode == 'class' else [n]
            for nm in names:
                slots = [va for va, v in B.binds.items() if v[0] == nm]
                if not slots: continue
                hits = []
                for sl in slots: hits += B.loads(sl)
                hits += B.calls([st for st, v in B.stub.items() if v == nm] + [pc for pc, (o, n) in B.island.items() if not o and n == nm])
                weak = any(B.binds[sl][1] for sl in slots)
                report(B, '%s (%s, %d slot(s) in %s)' % (nm, 'weak' if weak else 'strong', len(slots), ','.join(sorted({B.secof(sl) or '?' for sl in slots}))), sorted(hits), ctx)
