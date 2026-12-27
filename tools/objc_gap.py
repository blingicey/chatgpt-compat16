"""Objective-C API gap between what the app uses (minimum OS 18) and what iOS 16 has.

Subcommands
  app <bundle.app> --data apps/<app>/data/objc_app_objc.tsv [--json x.json]
        (offline, needs the unpacked app) static ObjC metadata of every Mach-O: selector references, methods the
        app's own classes / categories define, imported classes, linked system libraries. The data file holds
        no app-internal names: selectors only as FNV-1a hashes (flag d = an app class defines it), plus the
        names of the system libraries and of the imported classes.
  ciquery <api_all.tsv> <data.tsv>                         (CI) query file for the objc_inv tool
  cidiff <api_all.tsv> <data.tsv> <dump new> <dump old> <outdir>
        (CI) what the iOS 18 runtime has and iOS 16.4 lacks, for the selectors the app references
  cand <api_app.tsv.gz> <rt dir> <data.tsv> [--inc shim/ObjCInventoryData.inc] [--tsv apps/<app>/data/objc_candidates.tsv]
        candidate table: every (class, selector) the app can send that iOS 16.4 does not answer, with the
        decision M (must be answered) / W (newer than the deployment target) / I (informational)
  inc <objc_candidates.tsv> <objc_app_objc.tsv> <output.inc>
        recreate the simulator-only candidate table from the selected profile
  verify <apps/<app>/data/objc_candidates.tsv> <sim-result dir>
        cross-check manifest coverage, missing mandatory pairs and replacement method encodings
  unmatched <apps/<app>/data/objc_app_objc.tsv> <sim-result dir> [api_app.tsv.gz]
        group unexplained selector references by code use and protocol declarations. Reports counts and SDK names only.
See docs/objc_gap.md for the workflow."""
import struct, sys, os, json, re, collections

# ---------------------------------------------------------------- static ObjC metadata of a Mach-O
class MachO:
    """arm64 Mach-O, chained fixups (pointer formats 2 / 6) or classic LC_DYLD_INFO."""
    def __init__(self, path):
        self.path = path; self.b = b = open(path, 'rb').read()
        assert struct.unpack_from('<I', b, 0)[0] == 0xfeedfacf, 'thin 64-bit Mach-O expected'
        self.segs = []; self.sects = {}; self.dylibs = []; fix = None; self.minos = self.sdk = None; dyldinfo = None
        off = 32
        for _ in range(self.u32(16)):
            c, s = struct.unpack_from('<II', b, off)
            if c == 0x19:
                seg = b[off+8:off+24].split(b'\0')[0].decode()
                va, vs, fo, fs = struct.unpack_from('<QQQQ', b, off+24); self.segs.append((seg, va, vs, fo, fs))
                for i in range(self.u32(off+64)):
                    so = off + 72 + i*80
                    sn = b[so:so+16].split(b'\0')[0].decode()
                    a, sz = struct.unpack_from('<QQ', b, so+32)
                    self.sects.setdefault(sn, []).append((a, sz, self.u32(so+48), seg))
            elif c in (0xc, 0x80000018, 0x8000001f, 0x80000023):
                self.dylibs.append((b[off+self.u32(off+8):off+s].split(b'\0')[0].decode(), c == 0x80000018))
            elif c == 0x32: self.minos, self.sdk = struct.unpack_from('<II', b, off+12)
            elif c == 0x80000034: fix = struct.unpack_from('<II', b, off+8)
            elif c in (0x22, 0x80000022): dyldinfo = struct.unpack_from('<10I', b, off+8)
            off += s
        self.base = min(va for seg, va, vs, fo, fs in self.segs if seg == '__TEXT')
        self.binds = {}      # vmaddr of a pointer slot -> (import name, weak, lib ordinal)
        self.imports = []
        self.chained = fix is not None; self.ptrfmt = None
        if fix: self._chained(fix[0])
        elif dyldinfo: self._dyldinfo(dyldinfo)

    def u32(self, o): return struct.unpack_from('<I', self.b, o)[0]
    def u64(self, o): return struct.unpack_from('<Q', self.b, o)[0]
    def v2o(self, va):
        for seg, v, vs, fo, fs in self.segs:
            if v <= va < v + fs: return fo + va - v
        return None
    def cstr(self, va):
        o = self.v2o(va)
        if o is None: return None
        return self.b[o:self.b.index(b'\0', o)].decode('utf8', 'replace')
    def ptr(self, va):
        """pointer stored at vmaddr va -> ('bind', name) | ('ptr', target vmaddr) | None"""
        if va in self.binds: return ('bind', self.binds[va][0])
        o = self.v2o(va)
        if o is None: return None
        raw = self.u64(o)
        if raw == 0: return None
        if self.chained:
            t = raw & 0xfffffffff
            if self.ptrfmt == 6: t += self.base
            return ('ptr', t)
        return ('ptr', raw & 0x0000ffffffffffff)
    def tgt(self, va):
        p = self.ptr(va); return p[1] if p and p[0] == 'ptr' else None

    def _chained(self, fo):
        b = self.b
        _, starts_off, imp_off, sym_off, imp_cnt, imp_fmt, _ = struct.unpack_from('<IIIIIII', b, fo)
        names = []
        for i in range(imp_cnt):
            if imp_fmt == 1:
                v = self.u32(fo + imp_off + i*4); lib = v & 0xff; weak = (v >> 8) & 1; no = v >> 9
            elif imp_fmt == 2:
                v = self.u32(fo + imp_off + i*8); lib = v & 0xff; weak = (v >> 8) & 1; no = v >> 9
            else:
                v = self.u64(fo + imp_off + i*16); lib = v & 0xffff; weak = (v >> 16) & 1; no = v >> 32
            names.append((b[fo+sym_off+no:b.index(b'\0', fo+sym_off+no)].decode('utf8', 'replace'), weak, lib))
        self.imports = names
        for si in range(self.u32(fo + starts_off)):
            so = self.u32(fo + starts_off + 4 + si*4)
            if not so: continue
            base = fo + starts_off + so
            _, page_size, pfmt = struct.unpack_from('<IHH', b, base)
            seg_off = self.u64(base+8); pc = struct.unpack_from('<H', b, base+20)[0]
            self.ptrfmt = pfmt
            segva = next(s[1] for s in self.segs if s[3] == seg_off and s[4])
            for p in range(pc):
                ps = struct.unpack_from('<H', b, base+22+p*2)[0]
                if ps == 0xffff: continue
                o = seg_off + p*page_size + ps
                while True:
                    raw = self.u64(o)
                    if raw >> 63: self.binds[segva + (o - seg_off)] = names[raw & 0xffffff]
                    nxt = (raw >> 51) & 0xfff
                    if not nxt: break
                    o += nxt * 4

    def _dyldinfo(self, di):
        b = self.b
        _, _, bind_off, bind_sz, _, _, lazy_off, lazy_sz, _, _ = di
        def uleb(o):
            r = sh = 0
            while True:
                x = b[o]; o += 1; r |= (x & 0x7f) << sh; sh += 7
                if not x & 0x80: return r, o
        for start, size, lazy in ((bind_off, bind_sz, False), (lazy_off, lazy_sz, True)):
            o = start; end = start + size; seg = 0; addr = 0; name = None; weak = 0; lib = 0
            def bind(): self.binds[self.segs[seg][1] + addr] = (name, weak, lib)
            while o < end:
                op = b[o] & 0xf0; imm = b[o] & 0x0f; o += 1
                if op == 0x00:
                    if not lazy: break
                elif op == 0x10: lib = imm
                elif op == 0x20: lib, o = uleb(o)
                elif op == 0x30: lib = imm - 16 if imm else 0
                elif op == 0x40:
                    e = b.index(b'\0', o); name = b[o:e].decode('utf8', 'replace'); weak = imm & 1; o = e + 1
                elif op == 0x60: _, o = uleb(o)
                elif op == 0x70: seg = imm; addr, o = uleb(o)
                elif op == 0x80: v, o = uleb(o); addr = (addr + v) & 0xffffffffffffffff
                elif op == 0x90: bind(); addr += 8
                elif op == 0xa0: bind(); v, o = uleb(o); addr = (addr + 8 + v) & 0xffffffffffffffff
                elif op == 0xb0: bind(); addr += 8 + imm*8
                elif op == 0xc0:
                    cnt, o = uleb(o); skip, o = uleb(o)
                    for _ in range(cnt): bind(); addr += 8 + skip
                elif op == 0xd0: break
        self.imports = sorted(set(self.binds.values()))

    def sect_ptrs(self, name):
        for a, sz, fo, seg in self.sects.get(name, []):
            for va in range(a, a + sz, 8): yield va
    def selrefs(self):
        """{selector: vmaddr of its __objc_selrefs slot}"""
        out = {}
        for va in self.sect_ptrs('__objc_selrefs'):
            t = self.tgt(va)
            if t: out[self.cstr(t)] = va
        return out
    def method_list(self, va):
        if not va: return []
        o = self.v2o(va)
        if o is None: return []
        ent, cnt = struct.unpack_from('<II', self.b, o); out = []
        size = ent & 0xffff
        if ent & 0x80000000:                                   # relative method list
            for i in range(cnt):
                e = va + 8 + i*12
                n, t, _ = struct.unpack_from('<iii', self.b, o + 8 + i*12)
                if ent & 0x40000000: sel = self.cstr(e + n)
                else:
                    s = self.tgt(e + n); sel = self.cstr(s) if s else None
                out.append((sel, self.cstr(e + 4 + t)))
        else:
            for i in range(cnt):
                e = va + 8 + i*size
                s = self.tgt(e); t = self.tgt(e + 8)
                out.append((self.cstr(s) if s else None, self.cstr(t) if t else None))
        return out
    def proto_list(self, va):
        if not va: return []
        o = self.v2o(va); out = []
        for i in range(self.u64(o)):
            p = self.tgt(va + 8 + i*8)
            if p:
                n = self.tgt(p + 8); out.append(self.cstr(n) if n else '?')
        return out
    def class_ro(self, cls):
        d = self.tgt(cls + 32)
        return (d & ~7) if d else None
    def class_name(self, cls):
        ro = self.class_ro(cls); n = self.tgt(ro + 24) if ro else None
        return self.cstr(n) if n else hex(cls)
    def class_info(self, cls):
        ro = self.class_ro(cls)
        if ro is None: return None
        sup = self.ptr(cls + 8)
        supn = None if not sup else ('import', sup[1]) if sup[0] == 'bind' else ('local', self.class_name(sup[1]))
        meths = [('-', s, t) for s, t in self.method_list(self.tgt(ro + 32))]
        meta = self.ptr(cls)
        if meta and meta[0] == 'ptr':
            mro = self.class_ro(meta[1])
            if mro: meths += [('+', s, t) for s, t in self.method_list(self.tgt(mro + 32))]
        return dict(name=self.class_name(cls), super=supn, methods=meths, protocols=self.proto_list(self.tgt(ro + 40)),
                    swift=bool(self.tgt(cls + 32) & 3))
    def classes(self):
        for va in list(self.sect_ptrs('__objc_classlist')):
            c = self.tgt(va)
            if c:
                i = self.class_info(c)
                if i: yield i
    def categories(self):
        for va in list(self.sect_ptrs('__objc_catlist')):
            c = self.tgt(va)
            if not c: continue
            n = self.tgt(c); cls = self.ptr(c + 8)
            cn = None if not cls else ('import', cls[1]) if cls[0] == 'bind' else ('local', self.class_name(cls[1]))
            meths = [('-', s, t) for s, t in self.method_list(self.tgt(c + 16))] + [('+', s, t) for s, t in self.method_list(self.tgt(c + 24))]
            yield dict(name=self.cstr(n) if n else '?', cls=cn, methods=meths, protocols=self.proto_list(self.tgt(c + 32)))
    def protocols(self):
        for va in list(self.sect_ptrs('__objc_protolist')):
            p = self.tgt(va)
            if not p: continue
            n = self.tgt(p + 8); ms = []
            for k, o in (('-', 24), ('+', 32), ('-?', 40), ('+?', 48)):
                ms += [(k, s, t) for s, t in self.method_list(self.tgt(p + o))]
            yield dict(name=self.cstr(n) if n else '?', protocols=self.proto_list(self.tgt(p + 16)), methods=ms)
    def class_imports(self):
        """{class: weak} for every _OBJC_CLASS_$_ import (weak only if every import of it is weak)"""
        out = {}
        for n, w, lib in self.imports:
            if n.startswith('_OBJC_CLASS_$_'): out[n[14:]] = bool(w) and out.get(n[14:], True)
        return out

def images(app, values):
    """Include unpatched embedded frameworks that ship with this profile."""
    from pathlib import Path
    from app_profile import binaries
    paths = binaries(values)
    omitted = values.get("OMIT_FRAMEWORKS", "").split()
    for fw in sorted((Path(app) / "Frameworks").glob("*.framework")):
        if fw.name in omitted:
            continue
        exe = fw / fw.stem
        rel = exe.relative_to(app).as_posix()
        if exe.is_file() and rel not in paths.values():
            if fw.stem in paths:
                raise ValueError(f"Ambiguous framework key {fw.stem}")
            paths[fw.stem] = rel
    return paths

def fnv(s):
    h = 0xcbf29ce484222325
    for c in s.encode('utf8'): h = ((h ^ c) * 0x100000001b3) & 0xffffffffffffffff
    return h

def cmd_app(argv):
    app = argv[0]; data = argv[argv.index('--data') + 1]
    js = argv[argv.index('--json') + 1] if '--json' in argv else None
    from app_profile import profile, ROOT
    values = profile()
    folder = ROOT / values["APP_DATA"]
    out = {}; refs = collections.defaultdict(set); defined = set(); libs = collections.defaultdict(set); klass = {}
    code = set()         # selectors loaded / called by code (the rest only appear in the app's own method lists)
    from selcallers import Bin
    import numpy as np
    for k, rel in images(app, values).items():
        m = Bin(os.path.join(app, rel))
        slot = m.selrefs(); pc, tg = m.adrp_pairs()
        loaded = set(int(v) for v in np.unique(tg[np.isin(tg, np.array(sorted(slot.values()), dtype=np.int64))])) if slot else set()
        code |= {x for x, va in slot.items() if va in loaded} | (set(m.ostub.values()) & set(slot))
        cl = list(m.classes()); ca = list(m.categories()); pr = list(m.protocols()); sr = m.selrefs()
        out[k] = dict(minos=m.minos, sdk=m.sdk, selrefs=sr, classes=cl, categories=ca, protocols=pr,
                      class_imports=m.class_imports(), dylibs=m.dylibs)
        for s in sr: refs[s].add(k)
        for c in cl + ca:
            for _, s, _ in c['methods']: defined.add(s)
        for p, weak in m.dylibs:
            if p.startswith(('/System/', '/usr/lib/')): libs[p].add(k)
        for c, w in m.class_imports().items():
            klass.setdefault(c, {})[k] = 'W' if w else 'S'
        print(k, 'minos %x' % (m.minos or 0), 'selrefs', len(sr), 'classes', len(cl), 'categories', len(ca), file=sys.stderr)
    local = {c['name'] for v in out.values() for c in v['classes']}
    # classes the build could not find on iOS 16 (data/genuine_*.tsv): ask the runtime for their details
    detail = set()
    for f in sorted(folder.glob("genuine_*.tsv")):
        for l in f.read_text(encoding='utf-8-sig').splitlines():
            mm = re.search(r'_OBJC_CLASS_\$_(\w+)', l)
            if mm: detail.add(mm.group(1))
    with open(data, 'w', encoding='utf8', newline='\n') as f:
        f.write('# generated by tools/objc_gap.py app (static ObjC metadata of the app; selectors as FNV-1a 64 hashes)\n')
        f.write('# L system library <TAB> binaries | K imported class <TAB> S strong / W weak per binary | X class: detail wanted\n')
        f.write('# H selector hash <TAB> flags: d = an app class or category defines it, c = app code loads or calls it\n')
        f.write('#   (no c: no direct load/call found; indirect sends are still possible)\n')
        for p in sorted(libs): f.write('L\t%s\t%s\n' % (p, ','.join(sorted(libs[p]))))
        for c in sorted(klass):
            if c in local: continue
            f.write('K\t%s\t%s\n' % (c, ','.join('%s:%s' % kv for kv in sorted(klass[c].items()))))
        for c in sorted(detail): f.write('X\t%s\n' % c)
        for s in sorted(refs, key=fnv):
            f.write('H\t%016x\t%s\n' % (fnv(s), (('d' if s in defined else '') + ('c' if s in code else '')) or '-'))
    print('selrefs', len(refs), 'app-defined', sum(1 for s in refs if s in defined), 'code-referenced', len(code), 'system libs', len(libs),
          'imported classes', sum(1 for c in klass if c not in local), 'detail', len(detail), file=sys.stderr)
    if js:
        json.dump(dict(bins=out, refs={s: sorted(v) for s, v in refs.items()}, defined=sorted(defined), code=sorted(code)), open(js, 'w'))

# ---------------------------------------------------------------- CI side
def read_data(path):
    libs = []; klass = {}; detail = []; hashes = {}
    with open(path, encoding='utf8') as source:
        for l in source:
            f = l.rstrip('\n').split('\t')
            if f[0] == 'L': libs.append(f[1])
            elif f[0] == 'K': klass[f[1]] = f[2]
            elif f[0] == 'X': detail.append(f[1])
            elif f[0] == 'H': hashes[int(f[1], 16)] = f[2]
    return libs, klass, detail, hashes

def read_api(path):
    """-> members [(kind, ver, vsrc, ckind, container, category, selector, type, flags)], classes {name: (super, ver, [protos])},
          adopts {class: set(protos)}, protos {name: (ver, [parents])}"""
    M = []; I = {}; A = collections.defaultdict(set); P = {}
    op = __import__('gzip').open if path.endswith('.gz') else open
    for l in op(path, 'rt', encoding='utf8'):
        f = l.rstrip('\n').split('\t')
        if f[0] == 'M': M.append(tuple(f[1:10]))
        elif f[0] == 'I':
            I[f[1]] = (f[2], f[3], [x for x in f[4].split(',') if x]); A[f[1]].update(x for x in f[4].split(',') if x)
        elif f[0] == 'A': A[f[1]].update(x for x in f[4].split(',') if x)
        elif f[0] == 'P': P[f[1]] = (f[2], [x for x in f[3].split(',') if x])
    return M, I, A, P

def cmd_ciquery(argv):
    M, I, A, P = read_api(argv[0]); libs, klass, detail, hashes = read_data(argv[1])
    w = sys.stdout.write
    for p in libs:
        if p.startswith('/System/Library/Frameworks/') or p.startswith('/System/Library/PrivateFrameworks/'): w('L\t%s\n' % p)
    for h in sorted(hashes): w('H\t%016x\n' % h)
    q = set()
    for kind, ver, vsrc, ckind, cont, cat, sel, typ, fl in M:
        if ckind in ('I', 'C') and fnv(sel) in hashes: q.add((cont, kind, sel))
    for c, k, s in sorted(q): w('Q\t%s\t%s\t%s\n' % (c, k, s))
    for c in sorted(klass): w('K\t%s\n' % c)
    for c in detail: w('D\t%s\n' % c)
    sys.stderr.write('query: %d libs, %d hashes, %d member queries, %d classes, %d details\n' % (len(libs), len(hashes), len(q), len(klass), len(detail)))

def read_dump(path):
    d = dict(C={}, A=collections.defaultdict(set), M=collections.defaultdict(dict), R={}, K={}, D=[], V='', L=[], Z='')
    for l in open(path, encoding='utf8', errors='replace'):
        f = l.rstrip('\n').split('\t')
        t = f[0]
        if t == 'C' and len(f) >= 4: d['C'][f[1]] = (f[2], f[3])
        elif t == 'A' and len(f) >= 3: d['A'][f[1]].update(f[2].split(','))
        elif t == 'M' and len(f) >= 5: d['M'][(f[2], f[3])][f[1]] = f[4]
        elif t == 'R' and len(f) >= 8: d['R'][(f[1], f[2], f[3])] = (f[4] == '1', f[5] == '1', f[6], f[7])
        elif t == 'K' and len(f) >= 5: d['K'][f[1]] = (f[2] == '1', f[3], f[4])
        elif t.startswith('D'): d['D'].append(l)
        elif t == 'V': d['V'] = f[1]
        elif t == 'L': d['L'].append((f[1], f[2]))
        elif t == 'Z': d['Z'] = l.strip()
    return d

def cmd_cidiff(argv):
    M, I, A, P = read_api(argv[0]); libs, klass, detail, hashes = read_data(argv[1])
    new, old = read_dump(argv[2]), read_dump(argv[3]); outdir = argv[4]
    os.makedirs(outdir, exist_ok=True)
    C18, C16 = new['C'], old['C']
    def chain(C, c):
        seen = []
        while c and c in C and c not in seen:
            seen.append(c); c = C[c][0]
        return seen
    root_inst = lambda d, sel: any(r in d['M'].get(('-', sel), {}) for r in ('NSObject', 'NSProxy'))
    def responds(d, C, c, kind, sel):
        impl = d['M'].get((kind, sel), {})
        for x in chain(C, c):
            if x in impl: return x
        if kind == '+' and root_inst(d, sel): return 'NSObject(-)'
        return None
    kids = collections.defaultdict(list)
    for c, (s, _) in C18.items(): kids[s].append(c)
    hdr = collections.defaultdict(list)       # (class, kind, sel) -> [(ver, vsrc, ckind, category, flags)]
    pm = collections.defaultdict(list)        # (kind, sel) -> [(protocol, ver)]
    for kind, ver, vsrc, ckind, cont, cat, sel, typ, fl in M:
        if ckind == 'P': pm[(kind, sel)].append((cont, ver))
        else: hdr[(cont, kind, sel)].append((ver, vsrc, ckind, cat, fl))
    def proto_closure(ps):
        out = set(); todo = list(ps)
        while todo:
            p = todo.pop()
            if p in out: continue
            out.add(p); todo += P.get(p, ('', []))[1]
        return out
    def conforms18(c):
        ps = set()
        for x in chain(C18, c): ps |= new['A'].get(x, set()) | A.get(x, set())
        return proto_closure(ps)
    rows = {}
    for (kind, sel), impl in new['M'].items():
        for c, types in impl.items():
            if c in C16:
                if not responds(old, C16, c, kind, sel): rows[(c, kind, sel)] = (types, '')
            else:                                   # class new in iOS 18: its subclasses that iOS 16 has
                todo = list(kids.get(c, []))
                while todo:
                    x = todo.pop()
                    if x in C16:
                        if not responds(old, C16, x, kind, sel) and responds(new, C18, x, kind, sel) == c: rows.setdefault((x, kind, sel), (types, c))
                    else: todo += kids.get(x, [])
    # keep the topmost class only
    keep = {}
    for (c, kind, sel), v in rows.items():
        if any((a, kind, sel) in rows for a in chain(C16, c)[1:]): continue
        keep[(c, kind, sel)] = v
    with open(os.path.join(outdir, 'rt_gained.tsv'), 'w', encoding='utf8', newline='\n') as f:
        f.write('# methods that exist on %s and not on %s, on classes both have (selectors the app references)\n' % (new['V'], old['V']))
        f.write('# class\tkind\tselector\ttypes(new)\tvia new superclass\tpublic class\theader availability\tpublic protocols declaring it\timage\tapp defines selector\n')
        for (c, kind, sel), (types, via) in sorted(keep.items()):
            h = ';'.join('%s/%s/%s%s%s' % (v, s, ck, ':' + cat if cat else '', '/' + fl if fl else '') for v, s, ck, cat, fl in hdr.get((c, kind, sel), []))
            conf = conforms18(c)
            pr = ';'.join('%s/%s' % (p, v) for p, v in pm.get((kind, sel), []) if p in conf)
            f.write('\t'.join([c, kind, sel, types, via, '1' if c in I else '0', h, pr, C18[c][1], hashes.get(fnv(sel), '?')]) + '\n')
    # header-declared members: declared for a class that iOS 16.4 has, not answered there
    with open(os.path.join(outdir, 'hdr_gap.tsv'), 'w', encoding='utf8', newline='\n') as f, \
         open(os.path.join(outdir, 'hdr_noclass.tsv'), 'w', encoding='utf8', newline='\n') as g:
        f.write('# header-declared members (selector referenced by the app) that the class does not answer on %s\n' % old['V'])
        f.write('# class\tkind\tselector\theader availability\tanswers on new\towner on new\ttypes on new\n')
        nocls = collections.defaultdict(set)
        for (c, kind, sel), (ex, resp, owner, types) in sorted(old['R'].items()):
            nx, nresp, nowner, ntypes = new['R'].get((c, kind, sel), (False, False, '', ''))
            h = ';'.join('%s/%s/%s%s%s' % (v, s, ck, ':' + cat if cat else '', '/' + fl if fl else '') for v, s, ck, cat, fl in hdr.get((c, kind, sel), []))
            if not ex: nocls[(c, nx)].add(kind + sel); continue
            if not resp: f.write('\t'.join([c, kind, sel, h, '1' if nresp else '0', nowner, ntypes]) + '\n')
        g.write('# classes with header-declared members the app references by selector, missing on %s\n# class\ton new\tclass availability\tmembers\n' % old['V'])
        for (c, nx), ms in sorted(nocls.items()): g.write('%s\t%d\t%s\t%s\n' % (c, nx, I.get(c, ('', '-'))[1], ' '.join(sorted(ms)[:40])))
    with open(os.path.join(outdir, 'classes.tsv'), 'w', encoding='utf8', newline='\n') as f:
        f.write('# classes the app imports\n# class\timport per binary\ton new\ton old\tsuper(new)\timage(new)\theader availability\n')
        for c in sorted(klass):
            n = new['K'].get(c, (False, '', '')); o = old['K'].get(c, (False, '', ''))
            f.write('\t'.join([c, klass[c], '1' if n[0] else '0', '1' if o[0] else '0', n[1], n[2], I.get(c, ('', '?'))[1]]) + '\n')
    open(os.path.join(outdir, 'detail_new.txt'), 'w', encoding='utf8', newline='\n').write(''.join(new['D']))
    open(os.path.join(outdir, 'detail_old.txt'), 'w', encoding='utf8', newline='\n').write(''.join(old['D']))
    # header rows the app can reach: selector referenced by the app, or introduced in 16.0+
    with __import__('gzip').open(os.path.join(outdir, 'api_app.tsv.gz'), 'wt', encoding='utf8', newline='\n') as f:
        for l in (__import__('gzip').open if argv[0].endswith('.gz') else open)(argv[0], 'rt', encoding='utf8'):
            t = l.split('\t')
            if t[0] == 'M':
                v = t[2]
                if fnv(t[7]) in hashes or (v != '-' and float(v) >= 16.0): f.write(l)
            elif t[0] == 'Y':
                if t[1] != '-' and float(t[1]) >= 16.0: f.write(l)
            else: f.write(l)
    with open(os.path.join(outdir, 'summary.txt'), 'w', encoding='utf8', newline='\n') as f:
        f.write('new: %s  %s\nold: %s  %s\n' % (new['V'], new['Z'], old['V'], old['Z']))
        f.write('libraries not loadable: new %s | old %s\n' % ([os.path.basename(p) for p, ok in new['L'] if ok != '1'], [os.path.basename(p) for p, ok in old['L'] if ok != '1']))
        f.write('classes: new %d old %d common %d\n' % (len(C18), len(C16), len(set(C18) & set(C16))))
        f.write('runtime-gained methods on common classes (topmost): %d, on public classes: %d\n' % (len(keep), sum(1 for k in keep if k[0] in I)))
        f.write('imported classes missing on old: %s\n' % ' '.join(sorted(c for c in klass if c in old['K'] and not old['K'][c][0])))
        f.write('imported classes missing on new: %s\n' % ' '.join(sorted(c for c in klass if c in new['K'] and not new['K'][c][0])))
    sys.stdout.write(open(os.path.join(outdir, 'summary.txt'), encoding='utf8').read())

# ---------------------------------------------------------------- candidate table for the in-app check
# Stand-ins that libGPTCompat16 provides for classes iOS 16 does not have, and for protocol-typed objects our
# back-fills hand to the app: every member of these that the app references by selector must be answered.
STANDIN_EXTRA = {            # class -> (introduced, why)
    'UIUpdateInfo': ('18.0', 'handed to UIUpdateLink action handlers by our UIUpdateLink'),
}
STANDIN_PROTO = {            # our class -> public protocol it stands in for
    'GPTCMutableTraits': 'UIMutableTraits',      # argument of +[UITraitCollection traitCollectionWithTraits:] blocks
}
OLD_PROTO_OK = 16.0          # a protocol member introduced before this is not new API (the class newly adopts an old protocol)

def vnum(v):
    try: return float(v)
    except (TypeError, ValueError): return None

def cmd_cand(argv):
    api, rt, data = argv[0], argv[1], argv[2]
    inc = argv[argv.index('--inc') + 1] if '--inc' in argv else None
    tsv = argv[argv.index('--tsv') + 1] if '--tsv' in argv else None
    M, I, A, P = read_api(api); libs, klass, detail, hashes = read_data(data)
    with open(os.path.join(rt, 'summary.txt'), encoding='utf8') as f:
        summary = f.read()
    # Never turn a failed or interrupted runtime survey into an apparently empty gap list.
    if len(re.findall(r'^(?:new|old): .*\bZ\tclasses=[1-9]', summary, re.M)) != 2:
        raise ValueError('runtime inventory did not finish on both OS versions')
    flags = lambda sel: hashes.get(fnv(sel), None)
    members = collections.defaultdict(list)         # container -> [(kind, sel, ver, vsrc, flags, ckind)]
    for kind, ver, vsrc, ckind, cont, cat, sel, typ, fl in M: members[cont].append((kind, sel, ver, vsrc, fl, ckind))
    def pclosure(ps):
        out = []; todo = list(ps)
        while todo:
            x = todo.pop(0)
            if x in out: continue
            out.append(x); todo += P.get(x, ('', []))[1]
        return out
    rows = {}                                        # (class, kind, sel) -> dict
    def put(c, kind, sel, ver, src, need, why, types=''):
        k = (c, kind, sel)
        if k in rows and 'MWI'.index(rows[k]['need']) <= 'MWI'.index(need): return
        rows[k] = dict(ver=ver, src=src, need=need, why=why, types=types)

    # 1. runtime-gained methods (iOS 18 has them, iOS 16.4 does not; class exists on both)
    for l in open(os.path.join(rt, 'rt_gained.tsv'), encoding='utf8'):
        if l.startswith('#'): continue
        c, kind, sel, types, via, pub, hdr, proto, image, fl = l.rstrip('\n').split('\t')
        if sel.startswith(('_', '.')): continue
        hv = []                                      # header declarations for this class: (ver, vsrc, flags)
        for x in hdr.split(';') if hdr else []:
            f = x.split('/'); hv.append((f[0], f[1], f[3] if len(f) > 3 else ''))
        pv = []
        for x in proto.split(';') if proto else []:
            n, v = x.rsplit('/', 1); pv.append((n, v))
        if not hv and not pv:
            if pub == '1': put(c, kind, sel, '-', 'rt', 'I', 'not declared in any public header (private method of a public class)', types)
            continue
        if hv:
            ver, vsrc, hf = min(hv, key=lambda t: vnum(t[0]) or 0)
            if 'U' in hf: put(c, kind, sel, ver, 'rt', 'I', 'declared unavailable on iOS', types); continue
            v = vnum(ver)
            if v is not None and v > 18.0 and vsrc != 'k': put(c, kind, sel, ver, 'rt', 'W', 'introduced after the deployment target (call-site guard not proven)', types)
            else: put(c, kind, sel, ver, 'rt', 'M', 'class member' + (' (no availability of its own)' if vsrc in 'k-' else ''), types)
            continue
        newp = [(n, v) for n, v in pv if vnum(v) is not None and vnum(v) >= OLD_PROTO_OK]
        if not newp:
            put(c, kind, sel, pv[0][1], 'rt', 'I', 'class newly adopts the old protocol %s' % pv[0][0], types); continue
        n, v = min(newp, key=lambda t: vnum(t[1]))
        if pub != '1' and c not in ('UITextInputTraits',):
            put(c, kind, sel, v, 'rt', 'I', 'private class (%s member)' % n, types); continue
        put(c, kind, sel, v, 'rt', 'W' if vnum(v) > 18.0 else 'M', '%s member' % n, types)

    # 2. header-declared members a class of iOS 16.4 does not answer (also catches what iOS 18 answers by forwarding)
    for l in open(os.path.join(rt, 'hdr_gap.tsv'), encoding='utf8'):
        if l.startswith('#'): continue
        c, kind, sel, hdr, onnew, owner, types = l.rstrip('\n').split('\t')
        hv = []
        for x in hdr.split(';') if hdr else []:
            f = x.split('/'); hv.append((f[0], f[1], f[3] if len(f) > 3 else ''))
        if not hv or (c, kind, sel) in rows: continue
        ver, vsrc, hf = min(hv, key=lambda t: vnum(t[0]) or 0)
        v = vnum(ver)
        if 'U' in hf or v is None or v < 16.0: continue      # old API of class clusters / forwarding classes: not a gap
        put(c, kind, sel, ver, 'hdr', 'W' if v > 18.0 else 'M', 'class member (iOS 18 answers it by forwarding)' if onnew == '0' else 'class member', types)

    # 3. classes that do not exist on iOS 16.4
    classes = []
    types18 = {}
    for l in open(os.path.join(rt, 'detail_new.txt'), encoding='utf8'):
        f = l.rstrip('\n').split('\t')
        if f[0] == 'Dm': types18[(f[1], f[2], f[3])] = f[4]
    standins = {}
    for l in open(os.path.join(rt, 'classes.tsv'), encoding='utf8'):
        if l.startswith('#'): continue
        c, imp, onnew, onold, sup, image, hver = l.rstrip('\n').split('\t')
        if onold == '1': continue
        strong = ':S' in imp
        classes.append((c, hver, 'S' if strong else 'W', onnew, sup, image, imp))
        if strong: standins[c] = hver
    for c, (ver, why) in STANDIN_EXTRA.items(): standins[c] = ver
    for c, ver in sorted(standins.items()):
        seen = set()
        chain = [c]; x = I.get(c, ('',))[0]
        while x and x in standins: chain.append(x); x = I.get(x, ('',))[0]
        conts = list(chain)
        for y in chain: conts += [q for q in pclosure(sorted(A.get(y, []))) if q != 'NSObject']
        for cont in conts:
            for kind, sel, mver, vsrc, fl, ckind in members.get(cont, []):
                if (kind, sel) in seen or flags(sel) is None or 'U' in fl: continue
                seen.add((kind, sel))
                v = vnum(mver)
                put(c, kind, sel, mver, 'new', 'W' if (v is not None and v > 18.0 and vsrc == 'm') else 'M',
                    'member of a class iOS 16 lacks (stand-in)' + ('' if cont == c else ' via ' + cont), types18.get((c, kind, sel), ''))
    for c, proto in STANDIN_PROTO.items():
        seen = set()
        for cont in pclosure([proto]):
            if cont == 'NSObject': continue
            for kind, sel, mver, vsrc, fl, ckind in members.get(cont, []):
                if (kind, sel) in seen or flags(sel) is None or 'U' in fl: continue
                seen.add((kind, sel)); v = vnum(mver)
                put(c, kind, sel, mver, 'proto', 'W' if (v is not None and v > 18.0) else 'M', '%s member (object our back-fill passes to the app)' % cont)

    order = sorted(rows.items(), key=lambda kv: ('MWI'.index(kv[1]['need']), kv[0]))
    cnt = collections.Counter(r['need'] for _, r in order)
    sys.stderr.write('candidates: must=%d weak=%d info=%d; classes missing on iOS 16.4: %d (strong %d)\n' % (
        cnt['M'], cnt['W'], cnt['I'], len(classes), sum(1 for x in classes if x[2] == 'S')))
    if tsv:
        with open(tsv, 'w', encoding='utf8', newline='\n') as f:
            f.write('# generated by tools/objc_gap.py cand. need: M = must be answered on iOS 16, W = newer than the deployment target\n')
            f.write('# (guard not proven), I = informational. flags: d = an app class defines the selector, c = direct load or call found\n')
            f.write('# need\tclass\tkind\tselector\tintroduced\tsource\treason\ttypes (iOS 18)\tflags\n')
            for (c, kind, sel), r in order:
                f.write('\t'.join([r['need'], c, kind, sel, r['ver'], r['src'], r['why'], r['types'], flags(sel) or '?']) + '\n')
            f.write('# classes the app imports that iOS 16.4 does not have: class, introduced, import, on iOS 18, superclass, image, importers\n')
            for x in classes: f.write('K\t' + '\t'.join(x) + '\n')
    if inc:
        write_inc(inc, order, classes, hashes)
    return rows, classes


def cmd_inc(argv):
    manifest, data, inc = argv
    order, classes = [], []
    _, imports, _, hashes = read_data(data)
    with open(manifest, encoding="utf8") as source:
        for line in source:
            if line.startswith("#"):
                continue
            row = line.rstrip("\n").split("\t")
            if row[0] == "K" and len(row) == 8 and row[3] in ("S", "W"):
                if imports.get(row[1]) != row[7]:
                    raise ValueError("Class imports differ from application metadata: " + row[1])
                classes.append(row[1:])
            elif row[0] in ("M", "W", "I") and len(row) == 9 and row[2] in ("+", "-"):
                if hashes.get(fnv(row[3])) != row[8]:
                    raise ValueError("Selector flags differ from application metadata: " + row[3])
                order.append((tuple(row[1:4]), dict(need=row[0], ver=row[4], src=row[5])))
            else:
                raise ValueError("Invalid inventory row")
    write_inc(inc, order, classes, hashes)


def write_inc(inc, order, classes, hashes):
    q = lambda x: '"%s"' % x.replace('\\', '\\\\').replace('"', '\\"')
    with open(inc, 'w', encoding='utf8', newline='\n') as f:
        f.write('// generated by tools/objc_gap.py cand: do not edit. Included by ObjCInventory.m (simulator builds only).\n')
        f.write('static const InvCand kInvCand[] = {\n')
        for (c, kind, sel), r in order:
            f.write("    {%s, '%s', %s, %s, %s, '%s'},\n" % (q(c), kind, q(sel), q(r['ver']), q(r['src']), r['need']))
        f.write('    {NULL, 0, NULL, NULL, NULL, 0}\n};\n')
        f.write('static const InvClass kInvClasses[] = {\n')
        for x in classes: f.write("    {%s, %s, '%s'},\n" % (q(x[0]), q(x[1]), x[2]))
        f.write('    {NULL, NULL, 0}\n};\n')
        dh = sorted(h for h, fl in hashes.items() if 'd' in fl)
        f.write('// FNV-1a 64 of the selectors that the app\'s own classes / categories define (no names)\n')
        f.write('static const uint64_t kInvAppDefined[] = {\n')
        for i in range(0, len(dh), 6): f.write('    ' + ' '.join('0x%016xULL,' % h for h in dh[i:i + 6]) + '\n')
        f.write('};\n')


def cmd_unmatched(argv):
    data, folder, *sdk = argv
    hashes = read_data(data)[3]
    def rows(name):
        with open(os.path.join(folder, name), encoding='utf8') as stream:
            for line in stream:
                if line.strip() and not line.startswith('#'):
                    yield line.rstrip('\n').split('\t')
    refs = list(rows('objc_unimpl.txt'))
    names = sorted(set(row[0] for row in refs))
    if not names:
        print('no application selector references to classify')
        return
    print('unmatched selector/image pairs=%d unique selectors=%d' % (len(refs), len(names)))
    if len(set(map(fnv, names))) != len(names): raise ValueError('selector hash collision')
    protocol = {}
    if os.path.exists(os.path.join(folder, 'objc_protocols.tsv')):
        protocol = {int(key, 16): int(flags) for key, flags in rows('objc_protocols.tsv')}
        if set(protocol) != set(map(fnv, names)): raise ValueError('protocol scan does not match selector list')
    else:
        print('no runtime protocol scan supplied')
    public = collections.defaultdict(list)
    if sdk:
        for method in read_api(sdk[0])[0]:
            public[method[6]].append(method)
    numbers = collections.Counter()
    public_calls = []
    for name in names:
        h = fnv(name)
        usage = 'unknown' if h not in hashes else ('direct' if 'c' in hashes[h] else 'indirect-or-list')
        flags = protocol.get(h, 0)
        counts = [usage]
        if protocol:
            counts.append(('undeclared', 'required', 'optional', 'required+optional')[flags & 3])
            if flags & 16: counts.append('delegate-like')
            if flags & 4: counts.append('bundled')
            if flags & 8: counts.append('system')
        if sdk:
            members = public.get(name, [])
            concrete = [m for m in members if m[3] in ('I', 'C')]
            counts.append('SDK class' if concrete else 'SDK protocol' if members else 'outside SDK scan')
            if members and usage == 'direct':
                # Only the matched SDK declaration names may be printed.
                sources = sorted(set(m[4] + '@' + m[1] for m in concrete or members))
                public_calls.append(members[0][6] + ' ' + ','.join(sources))
        numbers[' '.join(counts)] += 1
    for key, number in sorted(numbers.items()): print('%s=%d' % (key, number))
    for call in public_calls: print('SDK direct ' + call)


# Exact receiver/selector exceptions reviewed in docs/objc_gap.md. This does not
# change the inventory or the verifier's strict nonzero exit for any missing API.
# A missing receiver, changed import or newly absent method still needs review.
REVIEWED_MISSING_METHODS = {
    (owner, '-', name)
    for owner, names in {
        'ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest': 'setExcludedCredentials:',
        'AVContentKey': 'revoke',
        'CKSyncEngine': 'state',
        'CKSyncEngineConfiguration': 'delegate setDelegate:',
        'GCController': 'input',
        'GCGearShifterElement': 'sources',
        'GCSteeringWheelElement': 'sources',
        'MTLCompileOptions': 'maxTotalThreadsPerThreadgroup',
        'MTLComputePipelineDescriptor': 'shaderValidation',
        'MTLMeshRenderPipelineDescriptor': 'shaderValidation',
        'MTLRenderPipelineDescriptor': 'shaderValidation',
        'MTLTileRenderPipelineDescriptor': 'shaderValidation',
        'NSURLProtocol': 'task',
        'PKDisbursementRequest': 'merchantIdentifier setMerchantCapabilities: setMerchantIdentifier: setSupportedNetworks: supportedNetworks',
    }.items() for name in names.split()
}


def reviewed_player_selector(manifest, row):
    # Only this 342 query has been reviewed. Both key paths identify
    # AVPlayerLayer, not AVSampleBufferDisplayLayer (docs/objc_gap.md).
    from pathlib import Path
    return (row == ['M', 'AVSampleBufferDisplayLayer', '-', 'isReadyForDisplay', '17.4',
                    'rt', 'class member', 'B16@0:8', 'c']
            and Path(manifest).resolve() == Path(__file__).resolve().parents[1]
            / 'apps' / 'chatgpt342' / 'data' / 'objc_candidates.tsv')


def cmd_verify(argv):
    """Cross-check compiled simulator coverage, including the ABI of replacement methods."""
    manifest, folder = argv
    expected = {}
    classes = {}
    reviewed_methods = REVIEWED_MISSING_METHODS.copy()
    for line in open(manifest, encoding='utf8'):
        if line.startswith('#'): continue
        f = line.rstrip('\n').split('\t')
        if f[0] == 'K':
            if len(f) != 8 or f[3] not in ('S', 'W') or f[1] in classes:
                raise ValueError('invalid inventory class entry')
            classes[f[1]] = f[3]
        else:
            if len(f) != 9 or f[0] not in ('M', 'W', 'I') or tuple(f[1:4]) in expected:
                raise ValueError('invalid inventory method entry')
            expected[tuple(f[1:4])] = (f[0], f[7])
            if reviewed_player_selector(manifest, f):
                reviewed_methods.add(tuple(f[1:4]))
    if not expected or not classes: raise ValueError('empty inventory manifest')
    seen, seen_classes, issues, gaps = set(), set(), [], []
    hits = collections.Counter()
    compared = reviewed = 0
    # Compact strings on class_addMethod omit byte offsets, while method_getTypeEncoding returns
    # both compact and offset-bearing forms. Keep digits inside array and struct encodings.
    def compact(types):
        depth, out = 0, []
        for c in types:
            depth += int(c in '[{(') - int(c in ']})')
            if depth or not c.isdigit(): out.append(c)
        return ''.join(out)

    for line in open(os.path.join(folder, 'objc_gap.txt'), encoding='utf8'):
        if line.startswith('# ERROR'): issues.append('inventory reported an error')
        if line.startswith('#'): continue
        f = line.rstrip('\n').split('\t')
        if len(f) < 2:
            issues.append('incomplete record')
            continue
        status, name = f[0:2]
        if status.startswith('CLASS-'):
            if (len(f) != 8 or name not in classes or name in seen_classes or classes[name] != f[5]
                    or status not in ('CLASS-MISSING', 'CLASS-SYS', 'CLASS-FILL')):
                issues.append('unexpected class record: ' + name)
                continue
            seen_classes.add(name)
            if status == 'CLASS-MISSING' and f[5] == 'S':
                issues.append('missing strong class: ' + name)
            continue
        key = tuple(f[1:4])
        if key not in expected or key in seen or len(f) != 9:
            issues.append('unexpected method record: ' + str(key))
            continue
        seen.add(key)
        need, abi = expected[key]
        if f[8] != need:
            issues.append('classification mismatch: ' + str(key))
        if need != 'M': continue
        hits[status] += 1
        label = '%s[%s %s]' % (f[2], name, f[3])
        if status not in ('SYS', 'FILL', 'DYN'):
            gaps.append(status + ' ' + label)
            if status == 'GAP' and key in reviewed_methods: reviewed += 1
        elif status == 'FILL' and abi:
            compared += 1
            if compact(f[7]) != compact(abi):
                issues.append('encoding mismatch: %s expected=%s got=%s' % (label, abi, f[7]))
    for key in sorted(set(expected) - seen): issues.append('method not checked: ' + str(key))
    for name in sorted(set(classes) - seen_classes): issues.append('class not checked: ' + name)
    print('checked %d/%d pairs, %d/%d classes, mandatory statuses %s' % (
        len(seen), len(expected), len(seen_classes), len(classes), dict(hits)))
    for msg in gaps + issues: print(msg)
    print('compared replacement encodings=%d/%d reviewed gaps=%d unreviewed gaps=%d' % (
        compared, hits['FILL'], reviewed, len(gaps) - reviewed))
    print('mandatory gaps=%d inventory or ABI errors=%d' % (len(gaps), len(issues)))
    if gaps or issues: raise SystemExit(1)

if __name__ == '__main__':
    cmds = {'app': cmd_app, 'ciquery': cmd_ciquery, 'cidiff': cmd_cidiff, 'cand': cmd_cand, 'inc': cmd_inc,
            'verify': cmd_verify, 'unmatched': cmd_unmatched}
    if len(sys.argv) < 2 or sys.argv[1] not in cmds: sys.exit(__doc__)
    cmds[sys.argv[1]](sys.argv[2:])
