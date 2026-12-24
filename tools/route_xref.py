"""Static helpers for a stripped arm64 Mach-O (ChatGPT.framework): string search, code xrefs, function bounds.

usage:
  route_xref.py <macho> str <regex> [--max N]         C strings matching the regex (address + text)
  route_xref.py <macho> xref <addr_hex|"text"> ...    code (adrp+add / adrp+ldr) that references the address
                                                      or the exact C string; prints the enclosing function start
  route_xref.py <macho> func <addr_hex>               start/end of the function containing the address
  route_xref.py <macho> calls <func_start_hex>        direct bl/b targets of a function (+ objc selector stubs)
  route_xref.py <macho> callers <func_start_hex>      functions with a direct bl/b to the address
Only text goes to stdout; nothing from the binary is written to disk.
"""
import sys, struct, re, mmap, bisect
import numpy as np


class MachO:
    def __init__(self, path):
        self.f = open(path, 'rb')
        self.m = mmap.mmap(self.f.fileno(), 0, access=mmap.ACCESS_READ)
        m = self.m
        self.sects = {}; self.segs = []; self.fstarts_cmd = None
        ncmds = struct.unpack_from('<I', m, 16)[0]; o = 32
        for _ in range(ncmds):
            c, s = struct.unpack_from('<II', m, o)
            if c == 0x19:
                seg = m[o+8:o+24].split(b'\0')[0].decode()
                va, vs, fo, fs = struct.unpack_from('<QQQQ', m, o+24); self.segs.append((seg, va, vs, fo, fs))
                for i in range(struct.unpack_from('<I', m, o+64)[0]):
                    q = o + 72 + i*80
                    sn = m[q:q+16].split(b'\0')[0].decode()
                    sva, ssz, sfo = struct.unpack_from('<QQI', m, q+32)
                    self.sects[(seg, sn)] = (sva, ssz, sfo)
            elif c == 0x26:
                self.fstarts_cmd = struct.unpack_from('<II', m, o+8)
            o += s
        self.text = self.sects[('__TEXT', '__text')]
        self._fs = None; self._ins = None

    def off(self, va):
        for _, v, vs, fo, fs in self.segs:
            if v <= va < v + fs: return fo + va - v
        return None

    def sect_of(self, va):
        for k, (sva, ssz, _) in self.sects.items():
            if sva <= va < sva + ssz: return k[1]
        return '?'

    def cstr(self, va, n=300):
        o = self.off(va)
        if o is None: return ''
        return self.m[o:o+n].split(b'\0')[0].decode('utf8', 'replace')

    @property
    def fstarts(self):
        if self._fs is None:
            fo, sz = self.fstarts_cmd; d = self.m[fo:fo+sz]; out = []; a = self.segs[0][1] if self.segs[0][0] == '__TEXT' else 0
            i = 0; n = len(d)
            while i < n:
                v = 0; sh = 0
                while True:
                    b = d[i]; i += 1
                    v |= (b & 0x7f) << sh; sh += 7
                    if not b & 0x80: break
                if v == 0: break
                a += v; out.append(a)
            self._fs = out
        return self._fs

    def func(self, va):
        fs = self.fstarts; i = bisect.bisect_right(fs, va) - 1
        if i < 0: return None, None
        return fs[i], (fs[i+1] if i + 1 < len(fs) else self.text[0] + self.text[1])

    @property
    def ins(self):
        if self._ins is None:
            tva, tsz, tfo = self.text
            self._ins = np.frombuffer(self.m, dtype='<u4', count=tsz // 4, offset=tfo)
        return self._ins

    def xrefs(self, targets):
        """adrp+add and adrp+ldr(literal pool/GOT) references to any of the target addresses."""
        tva = self.text[0]; ins = self.ins; res = []
        CH = 4_000_000
        tg = np.array(sorted(targets), dtype=np.int64)
        for s in range(0, len(ins) - 1, CH):
            a = ins[s:s+CH+1].astype(np.int64)
            isadrp = (a[:-1] & 0x9F000000) == 0x90000000
            idx = np.nonzero(isadrp)[0]
            if not len(idx): continue
            w = a[idx]; pcs = tva + (s + idx) * 4
            pimm = (((w >> 5) & 0x7ffff) << 2) | ((w >> 29) & 3)
            pimm = np.where(pimm & (1 << 20), pimm - (1 << 21), pimm)
            page = (pcs & ~0xfff) + (pimm << 12)
            nx = a[idx + 1]; rd = w & 31
            isadd = ((nx & 0xFFC00000) == 0x91000000) & (((nx >> 5) & 31) == rd)
            t1 = page + ((nx >> 10) & 0xfff)
            isldr = ((nx & 0xFFC00000) == 0xF9400000) & (((nx >> 5) & 31) == rd)
            t2 = page + ((nx >> 10) & 0xfff) * 8
            m1 = isadd & np.isin(t1, tg); m2 = isldr & np.isin(t2, tg)
            for p, t in zip(pcs[m1].tolist(), t1[m1].tolist()): res.append((p, t, 'add'))
            for p, t in zip(pcs[m2].tolist(), t2[m2].tolist()): res.append((p, t, 'ldr'))
        return sorted(res)

    def branches(self, lo, hi):
        tva = self.text[0]; a = self.ins[(lo - tva)//4:(hi - tva)//4].astype(np.int64)
        pcs = lo + np.arange(len(a), dtype=np.int64) * 4
        isb = ((a & 0x7C000000) == 0x14000000)
        imm = a & 0x03FFFFFF; imm = np.where(imm & 0x02000000, imm - 0x04000000, imm)
        out = []
        for p, t, w in zip(pcs[isb].tolist(), (pcs + imm*4)[isb].tolist(), a[isb].tolist()):
            if lo <= t < hi: continue
            out.append((p, t, 'bl' if w >> 31 else 'b'))
        return out

    def callers(self, target):
        tva = self.text[0]; ins = self.ins; res = []; CH = 8_000_000
        for s in range(0, len(ins), CH):
            a = ins[s:s+CH].astype(np.int64)
            isb = ((a & 0x7C000000) == 0x14000000)
            idx = np.nonzero(isb)[0]; w = a[idx]
            imm = w & 0x03FFFFFF; imm = np.where(imm & 0x02000000, imm - 0x04000000, imm)
            pcs = tva + (s + idx) * 4
            hit = (pcs + imm*4) == target
            res += pcs[hit].tolist()
        return res

    def objc_stub_sel(self, va):
        o = self.off(va); a, l = struct.unpack_from('<II', self.m, o)
        pimm = (((a >> 5) & 0x7ffff) << 2) | ((a >> 29) & 3)
        if pimm & (1 << 20): pimm -= 1 << 21
        ref = (va & ~0xfff) + (pimm << 12) + ((l >> 10) & 0xfff) * 8
        p = struct.unpack_from('<Q', self.m, self.off(ref))[0] & 0xffffffff
        return self.cstr(p)


def main():
    path, cmd, args = sys.argv[1], sys.argv[2], sys.argv[3:]
    mx = 40
    if '--max' in args: i = args.index('--max'); mx = int(args[i+1]); del args[i:i+2]
    M = MachO(path)
    if cmd == 'str':
        rx = re.compile(args[0].encode()); n = 0
        for k in (('__TEXT', '__cstring'), ('__TEXT', '__swift5_reflstr'), ('__TEXT', '__objc_methname'), ('__TEXT', '__oslogstring'), ('__TEXT', '__const')):
            if k not in M.sects: continue
            sva, ssz, sfo = M.sects[k]
            for mt in rx.finditer(M.m, sfo, sfo + ssz):
                s = mt.start()
                while s > sfo and M.m[s-1] != 0: s -= 1
                print('%#x %s "%s"' % (sva + s - sfo, k[1], M.cstr(sva + s - sfo))); n += 1
                if n >= mx: return
    elif cmd == 'xref':
        targets = {}
        for a in args:
            if re.fullmatch(r'0x[0-9a-fA-F]+', a): targets[int(a, 16)] = a
            else:
                pat = re.escape(a.encode()) + b'\0'
                for k in (('__TEXT', '__cstring'), ('__TEXT', '__swift5_reflstr'), ('__TEXT', '__objc_methname')):
                    sva, ssz, sfo = M.sects[k]
                    for mt in re.finditer(pat, M.m[sfo:sfo+ssz]):
                        s = mt.start()
                        if s == 0 or M.m[sfo + s - 1] == 0: targets[sva + s] = a
        for p, t, kind in M.xrefs(targets.keys()):
            lo, hi = M.func(p)
            print('%#x in func %#x..%#x (+%#x) -> %#x [%s] %s' % (p, lo, hi, p - lo, t, kind, targets[t][:60]))
    elif cmd == 'func':
        for a in args:
            lo, hi = M.func(int(a, 16)); print('%#x..%#x size %#x' % (lo, hi, hi - lo))
    elif cmd == 'calls':
        lo, hi = M.func(int(args[0], 16))
        for p, t, k in M.branches(lo, hi):
            sn = M.sect_of(t); e = ''
            if sn == '__objc_stubs': e = ' SEL ' + M.objc_stub_sel(t)
            print('%#x %s %#x %s%s' % (p, k, t, sn, e))
    elif cmd == 'callers':
        for a in args:
            for p in M.callers(int(a, 16))[:mx]:
                lo, hi = M.func(p); print('%#x in func %#x (+%#x)' % (p, lo, p - lo))


if __name__ == '__main__':
    main()
