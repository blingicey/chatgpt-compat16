"""Read-only arm64 import/Swift type inventory. Run from repository root.
python gpt/cover_scan.py path/to/ChatGPT.app .ci/local/sites.json
No executable bytes, asset strings or paths in the output.
"""
from collections import defaultdict
from pathlib import Path
import bisect
import json
import re
import struct
import sys
import numpy as np

sys.path.insert(0, 'tools')
from objc_gap import MachO as Binds
from route_xref import MachO

ROOT = Path('apps/chatgpt342')
DATA = ROOT/'data'


def profile(tag):
    wanted = set()
    for group in ('genuine', 'relocated'):
        for line in (DATA/f'{group}_{tag}.tsv').read_text().splitlines():
            if line.strip():
                wanted.add(line.split('\t')[-1])
    primary = {s.split()[1] for s in (DATA/f'report_{tag}.txt').read_text().splitlines()
               if s.startswith(('F\t', 'A\t', 'D\t')) and s.split()[1] in wanted}
    # The patcher also redirects weak functions to the compatibility ordinal
    # without demanding an export. Account for those slots even if absent.
    weak = {r.split('\t')[-1] for r in (DATA/f'genuine_{tag}.tsv').read_text().splitlines()
            if r.startswith('W\t') and re.search('SwiftUI|ViewStyle|UITrait',r)}
    return primary | weak


def scan(tag, path):
    code, imp = MachO(path), Binds(path)
    base = code.text[0]-code.text[2]
    starts = [x+base for x in code.fstarts]
    b = code.m
    wanted = profile(tag)
    got = {slot: info[0] for slot, info in imp.binds.items() if info[0] in wanted}
    rows = {s: defaultdict(list) for s in sorted(wanted)}
    def section(n, step=1):
        a, z, _ = code.sects.get(('__TEXT', n), (0, 0, 0))
        return range(a, a+z, step)

    def word(a):
        return struct.unpack_from('<I', b, a-base)[0]

    def rel(a):
        return a+struct.unpack_from('<i', b, a-base)[0]

    def func(a):
        return starts[bisect.bisect_right(starts, a)-1]

    def ident(a):
        s = code.cstr(a, 128)
        return s if re.fullmatch(r'[A-Za-z_]\w{0,120}', s) else '?'

    def owner(d):
        name = ident(rel(d+8))
        for _ in range(12):
            if not word(d) & 31:
                return ident(rel(d+8))+'.'+name
            if not word(d+4):
                break
            d = rel(d+4)
            if d & 1 or d < base or d >= base+len(b)-16:
                break
        return '?'

    types, roots = {}, defaultdict(set)
    text = section('__text')
    for p in section('__swift5_types', 4):
        d = rel(p)
        if d & 1:
            continue
        name = types[d] = owner(d)
        if word(d+12) and rel(d+12) in text:
            roots[rel(d+12)].add(name)
    symbolic = section('__swift5_typeref')
    def record(a, name, role):
        p = a
        while p in symbolic and b[p-base]:
            c = b[p-base]
            if c < 24:
                sym = got.get(rel(p+1))
                if sym:
                    rows[sym][role].append([p-base, name, a-base])
                p += 5
            else:
                p += 9 if c < 32 else 1

    for d, name in types.items():
        if word(d+16):
            desc = rel(d+16)
            for j in range(word(desc+12)):
                field = desc+20+j*(word(desc+8) >> 16)
                if word(field):
                    record(rel(field), name, 'field')
    for ptr in section('__swift5_proto', 4):
        desc = rel(ptr)
        name = types.get(rel(desc+4), '?')
        flags = word(desc+12)
        # The pattern of a direct conformance begins with the conformance
        # descriptor followed by function or associated-type witnesses. Only
        # use text pointers, and stop at a different pattern or non-code slot.
        if name != '?' and word(desc+8) and not flags & 0x10000:
            pattern = rel(desc+8)
            if imp.ptr(pattern) == ('ptr', desc):
                for j in range(1, 13):
                    ent = imp.ptr(pattern+8*j)
                    if not ent or ent[0] != 'ptr' or ent[1] not in text:
                        break
                    roots[ent[1]].add(name)
        if not flags & 0x10000 or flags >> 24:
            continue
        p = desc+16+4*bool(flags & 64)+12*((flags >> 8) & 255)
        for j in range(word(p)):
            req = p+4+j*8
            pc = rel(req+4)
            sym = got.get(rel(req)-1)
            if sym:
                rows[sym]['witness'].append([req-base, name, pc-base])
            if name != '?' and pc in text and word(req+4):
                roots[pc].add(name)
    assoc = section('__swift5_assocty')
    p = assoc.start
    while p+16 <= assoc.stop:
        n, stride = word(p+8), word(p+12)
        assert p+16+n*stride <= assoc.stop
        d = rel(p)
        name = types.get(rel(d+1), '?') if b[d-base] == 1 else '?'
        for j in range(n):
            field = p+16+j*stride
            record(rel(field+4), name, 'body' if ident(rel(field)) == 'Body' else 'assoc')
        p += 16+n*stride

    stubs = {}
    for pc in section('__stubs', 12):
        x, ldr = word(pc), word(pc+4)
        imm = ((x >> 29) & 3) | (((x >> 5) & 0x7ffff) << 2)
        slot = (pc & ~4095)+(((imm ^ 0x100000)-0x100000) << 12)+((ldr >> 10) & 4095)*8
        if slot in got:
            stubs[pc] = got[slot]
    # Walk direct calls and capture local callers of witness implementations.
    # An attribution through a shared helper is a candidate, never a dynamic trace.
    refs = []
    arrays = []
    for offset in range(0, len(code.ins), 2000000):
        a = code.ins[offset:offset+2000000]
        idx = np.flatnonzero((a & 0x7c000000) == 0x14000000)
        pc = code.text[0]+(idx.astype(np.int64)+offset)*4
        dst = pc+(((a[idx].astype(np.int64) & 0x3ffffff) ^ 0x2000000)-0x2000000)*4
        for source, dest in zip(pc[dst >= text.stop], dst[dst >= text.stop]):
            if int(dest) in stubs:
                refs.append((int(source), stubs[int(dest)], 'call'))
        keep = (dst >= text.start) & (dst < text.stop)
        arrays.append(((pc[keep]-base).astype(np.int32), (dst[keep]-base).astype(np.int32)))
    if got:
        refs.extend((pc, got[t], mode) for pc, t, mode in code.xrefs(got))
    labelled = {pc: sorted(v) for pc, v in roots.items() if len(v) < 6}
    candidates = {}
    if arrays:
        src, dest = [np.concatenate(parts) for parts in zip(*arrays)]
        del arrays
        # Linker branch islands are one-instruction functions. Count the
        # original B/BL sites once instead of counting their shared jump.
        islands = {pc-base: sym for pc, sym, kind in refs if kind == 'call'
                   and word(pc) >> 26 == 5 and pc == func(pc) and pc+4 == func(pc+4)}
        if islands:
            refs = [(pc, sym, kind) for pc, sym, kind in refs if pc-base not in islands]
            use = np.isin(dest, np.array(sorted(islands), dtype=np.int32))
            for s, d in zip(src[use].tolist(), dest[use].tolist()):
                refs.append((s+base, islands[d], 'call'))
        # Key-path patterns may be the only use of a property descriptor.
        # Count the code referencing the pattern separately from B/BL.
        table = section('__const', 4)
        if table:
            values = np.frombuffer(b, dtype='<i4', offset=table.start-base,
                                   count=(table.stop-table.start)//4)
            pcs = table.start+np.arange(len(values), dtype=np.int64)*4
            props = {p:s for p,s in got.items() if s.endswith('vpMV') and 'EnvironmentValues' in s}
            props_at = {}
            if props:
                mark = np.isin((pcs+values) & -4, np.array(sorted(props), dtype=np.int64))
                for field in pcs[mark].tolist():
                    p = field-28
                    if (p in table and not word(p+4) and not word(p+16)
                            and rel(p+8) in symbolic and rel(p+12) in symbolic
                            and code.sect_of(rel(p)) == '__bss'):
                        props_at[p] = props[rel(field) & -4]
                        rows[props_at[p]]['descriptor'].append([field-base, '?', p-base])
                for call, addr, mode in (code.xrefs(props_at) if props_at else []):
                    if mode == 'add':
                        refs.append((call, props_at[addr], 'keypath'))
        targets = {func(pc) for pc, _, _ in refs}
        # Resolve up to three intervening direct helpers, excluding high-fan-in
        # routines. Keep the nearest provenance. No inferred ownership by range.
        graph = defaultdict(set)
        # Escape closures are usually referenced by their code addresses,
        # not direct calls. Follow explicit address formation in the text
        # section, also when a child function never has a direct caller.
        unknown = targets-set(labelled)
        # Some key-path accessors are address-taken only. Require the two
        # type references and their zero delimiters in the pattern, plus a
        # relative pointer to this exact function. Never assign by closest
        # data address. Like a function reference, this gives a candidate.
        patterns = defaultdict(set)
        if table and unknown:
            hits = np.isin(pcs+values, np.array(sorted(unknown), dtype=np.int64))
            for slot in pcs[hits].tolist():
                for size in (28, 32, 36, 40, 44, 48):
                    p = slot-size
                    if (p in table and not word(p+4) and not word(p+16)
                            and rel(p+8) in symbolic and rel(p+12) in symbolic
                            and code.sect_of(rel(p)) == '__bss'):
                        patterns[p].add(rel(slot))
                        break
        probes = unknown | patterns.keys()
        for call, addr, mode in (code.xrefs(probes) if probes else []):
            if mode != 'add':
                continue
            for child in patterns.get(addr, (addr,)):
                if len(graph[child]) <= 40 and func(call) != child:
                    graph[child].add(func(call))
        frontier = unknown
        seen = set()
        for _ in range(4):
            if not frontier:
                break
            seen.update(frontier)
            use = np.isin(dest, np.array([p-base for p in frontier], dtype=np.int32))
            for s, d in zip(src[use].tolist(), dest[use].tolist()):
                s += base
                d += base
                parent = func(s)
                if s != d and parent != d and len(graph[d]) <= 40:
                    graph[d].add(parent)
            frontier = {p for d in frontier if len(graph[d]) <= 40 for p in graph[d]
                        if p not in seen and p not in labelled}
        for pc in targets-set(labelled):
            layer = {pc}
            for _ in range(4):
                layer = {p for d in layer if len(graph[d]) <= 40 for p in graph[d]}
                found = {n for p in layer for n in labelled.get(p, ())}
                if found or len(layer) > 200:
                    if len(found) <= 32:
                        candidates[pc] = sorted(found)
                    break
    # With no call-path owner, expose locality only if the adjacent labelled
    # functions agree. A named range is explicitly weaker than a caller.
    bounds = sorted(labelled)
    for pc, sym, kind in refs:
        start = func(pc)
        names = labelled.get(start) or ['~'+n for n in candidates.get(start, ())]
        if not names:
            def ranges(origin):
                i = bisect.bisect_left(bounds, origin)
                if 0 < i < len(bounds) and bounds[i]-bounds[i-1] < 0x18000:
                    near = {n.split('.')[0] for root in bounds[i-1:i+1] for n in labelled[root]}
                    if len(near) == 1 and '?' not in near:
                        return near.pop()
            vicinity = ranges(pc)
            if vicinity:
                names = ['^'+vicinity]
            elif len(graph[start]) in range(1, 10):
                local = {ranges(parent) for parent in graph[start]}
                if None not in local and len(local) == 1:
                    names = ['~^'+local.pop()]
        rows[sym][kind].append([pc-base, ','.join(names) or '?', start-base])
    print(tag, len(rows), len(got), len(stubs), len(refs), len(types), len(labelled), len(islands), flush=True)
    return rows


if __name__ == '__main__':
    paths = re.search('BINARIES="(.*)"', (ROOT/'app.env').read_text())[1].split()
    result = {tag: scan(tag, Path(sys.argv[1])/f) for tag, f in (v.split('=') for v in paths)}
    Path(sys.argv[2]).write_text(json.dumps(result), encoding='utf8')

