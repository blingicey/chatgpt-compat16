"""Offline baseline inventory. Read-only with respect to the app and CI inputs.
Run in the worktree root: python gpt/classify.py [app_dir dl_dir ifaces_dir]
Requires numpy. Counts arm64 sites, not executions. No binary output.
"""
from pathlib import Path
from collections import Counter, defaultdict
import csv
import re
import struct
import sys

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from app_profile import ROOT, binaries, profile


def lines(path):
    return path.read_text(encoding="utf-8").splitlines()


def inspect(path, imports, wanted):
    # Like tools/callers.py, but process all symbols at once and distinguish
    # slots from code sites. Fail on unknown formats instead of guessing.
    b = path.read_bytes()
    def read(fmt, pos):
        return struct.unpack_from("<" + fmt, b, pos)
    def u32(p):
        return read("I", p)[0]
    assert read("II", 0) == (0xfeedfacf, 0x100000c)
    sections, segments = {}, []
    off = 32
    for _ in range(u32(16)):
        cmd, size = read("II", off)
        if cmd == 0x19:
            segments.append(read("QQQQ", off + 24))
            for i in range(u32(off + 64)):
                p = off + 72 + i * 80
                name, seg = (s.rstrip(b"\0") for s in read("16s16s", p))
                if seg == b"__TEXT":
                    sections[name] = read("QQI", p + 32)
        elif cmd == 0x80000034:
            fix = u32(off + 8)
        off += size
    _, start, imp, strs, n, fmt, compress = read("7I", fix)
    assert fmt in (1, 2, 3) and not compress and n == len(imports)
    indices = {}
    for i, (weak, _, sym) in enumerate(imports):
        p = fix + imp + i * (4, 8, 16)[fmt - 1]
        val, shift, bit = (read("Q", p)[0], 32, 16) if fmt == 3 else (u32(p), 9, 8)
        pos = fix + strs + (val >> shift)
        assert b[pos:b.index(0, pos)].decode() == sym
        assert (val >> bit) & 1 == (weak == "W")
        if sym in wanted:
            indices[i] = sym
    slots = {}
    for i in range(u32(fix + start)):
        rel = u32(fix + start + 4 * (i + 1))
        if not rel:
            continue
        base = fix + start + rel
        page, fmt, offset, _, count = read("HHQIH", base + 4)
        assert fmt in (2, 6), fmt
        va, _, fileoff, _ = segments[i]
        for j in range(count):
            first, = read("H", base + 22 + j * 2)
            if first == 65535:
                continue
            assert first < 32768
            p = fileoff + page * j + first
            while True:
                val, = read("Q", p)
                if val >> 63 and (val & 0xffffff) in indices:
                    slots[va + p - fileoff] = indices[val & 0xffffff]
                step = ((val >> 51) & 4095) * 4
                if not step:
                    break
                p += step
    def load(pc, a, l):
        imm = ((a >> 29) & 3) | (((a >> 5) & 0x7ffff) << 2)
        return (pc & ~4095) + (((imm ^ 0x100000) - 0x100000) << 12) + ((l >> 10) & 4095) * 8
    stubs = {}
    sva, length, fo = sections.get(b"__stubs", (0, 0, 0))
    assert length % 12 == 0
    for k in range(0, length, 12):
        a, l = read("II", fo + k)
        assert a & 0x9f000000 == 0x90000000 and l & 0xffc00000 == 0xf9400000
        s = slots.get(load(sva + k, a, l))
        if s:
            stubs[sva + k] = s
    branches, loads = Counter(), Counter()
    va, size, fo = sections[b"__text"]
    ins = np.frombuffer(b, dtype="<u4", offset=fo, count=size // 4)
    for i in range(0, len(ins), 1 << 20):
        chunk = ins[i:i + (1 << 20)]
        idx = np.flatnonzero((chunk & 0x7c000000) == 0x14000000) + i
        d = (ins[idx].astype(np.int64) & 0x3ffffff) ^ 0x2000000
        tg = va + 4 * (idx + d - 0x2000000)
        branches.update(stubs[int(x)] for x in tg[np.isin(tg, list(stubs), kind="sort")])
        idx = np.flatnonzero((chunk & 0x9f000000) == 0x90000000) + i
        idx = idx[idx + 1 < len(ins)]
        a, l = ins[idx].astype(np.int64), ins[idx+1].astype(np.int64)
        mask = ((l & 0xffc00000) == 0xf9400000) & ((a & 31) == ((l >> 5) & 31))
        tg = load(va + idx[mask] * 4, a[mask], l[mask])
        loads.update(slots[int(x)] for x in tg[np.isin(tg, list(slots), kind="sort")])
    return Counter(slots.values()), branches, loads


def kind(s, k):
    if k == "A":
        return "async_pointer"
    if s.startswith("_OBJC_"):
        return "objc_metaclass" if "METACLASS" in s else "objc_class"
    if s.startswith("_$s"):
        for suffix, name in (("QOMQ", "opaque_descriptor"), ("Ma", "metadata_accessor"),
                             ("Mn", "type_descriptor"), ("Mp", "protocol_descriptor"),
                             ("Mc", "conformance_descriptor"), ("WP", "witness_table"),
                             ("WC", "enum_tag"), ("Tq", "method_descriptor"),
                             ("Tl", "associated_type"), ("Tn", "associated_conformance"),
                             ("Tb", "base_conformance"), ("MV", "property_descriptor"),
                             ("N", "metadata"), ("vM", "modify"), ("vg", "getter"),
                             ("vs", "setter"), ("vgZ", "static_getter"), ("cfC", "initializer")):
            if s.endswith(suffix):
                return name
    return "function" if k == "F" else "constant"


def main(app, dl, ifaces):
    if __package__:
        from .check_exports import plan
    else:
        from check_exports import plan
    stubs = set(re.findall(r'\.globl "([^"]+)"', (dl / "stubs.s").read_text()))
    data = set(lines(dl / "missing_data.txt"))
    syms = stubs | data
    assert not stubs & data
    dem = {s: d for _, s, d in (l.split("\t", 2) for l in lines(ifaces / "targets_demangled.tsv"))}
    values = profile()
    folder = ROOT / values["APP_DATA"]
    reports = {p.stem[7:]: {l[2:]: l[0] for l in lines(p) if l[:2] in ("F\t","A\t","D\t")}
               for p in folder.glob("report_*.txt")}
    refs = defaultdict(dict)
    syms.intersection_update(set().union(*(r.keys() for r in reports.values())))
    for key, rel in binaries(values).items():
        path = app / rel
        f = path.with_name(path.name + ".imports.txt")
        imports = [l.split("\t", 2) for l in lines(f)]
        matches = [(w, m, s) for w, m, s in imports if s in syms]
        if not matches:
            continue
        slots, branches, loads = inspect(path, imports, syms)
        for w, m, s in matches:
            assert key not in refs[s]
            refs[s][key] = (w, m.split("/")[-1], slots[s], branches[s], loads[s])
    rows = []
    for s in sorted(syms):
        hits = refs[s]
        patched = {k: v[s] for k, v in reports.items() if s in v}
        assert patched.keys() <= hits.keys() and len(set(patched.values())) == 1, s
        k = next(iter(patched.values()))
        assert (k == "D") == (s in data)
        status = "STRONG" if any(t[0] == "S" for t in hits.values()) else "WEAK"
        frameworks = ",".join(sorted(set(t[1] for t in hits.values())))
        counts = [sum(t[i] for t in hits.values()) for i in (2, 3, 4)]
        by_image = ";".join(f"{key}:{w}:{n}/{b}/{l}" for key,(w,_,n,b,l) in hits.items())
        route = plan(dict(symbol=s, strength=status, framework=frameworks, kind=kind(s, k))) if values["APP"] == "chatgpt328" else "review"
        rows.append([s, status, frameworks, k, kind(s, k), *counts, by_image,
                     ",".join(sorted(patched)), dem.get(s, ""), route])
    with (folder / "missing_classified.tsv").open("w", encoding="utf8", newline="") as f:
        writer = csv.writer(f, delimiter="\t", lineterminator="\n")
        writer.writerow("symbol strength framework target kind bindings stub_branches got_loads by_image_S_W_bind_branch_load reports demangled plan".split())
        writer.writerows(rows)
    print(len(rows), Counter((r[1], r[3]) for r in rows))


if __name__ == "__main__":
    if len(sys.argv) == 1 and profile()["APP"] != "chatgpt328":
        sys.exit("Specify app_dir dl_dir ifaces_dir for this profile")
    main(*map(Path, sys.argv[1:] or ["../new/x/Payload/" + profile()["BUNDLE"], "../compat16/dl", "../ifaces"]))
