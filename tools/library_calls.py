"""Read-only Library API audit for thin arm64 ChatGPT and OpenAIXPlat frameworks.

Use --verbose for individual report rows and the first static site per symbol.
Print only API names, profile entries, counts and numeric evidence. Ranges
are specific to each release. Direct code and data references are *potential*
edges, including unavailable branches. Dynamic dispatch is not solved here.
"""
import argparse
from bisect import bisect_right
from collections import Counter, defaultdict, deque
import csv
from pathlib import Path
import struct

from objc_gap import MachO as Imports
from os16_floor import Namespace, inventory
from os16_objc import read as objc_inventory
from route_xref import MachO


ROOT = Path(__file__).resolve().parents[1]
# Broad supplements for stripped local methods and closures of *all* view
# models. These windows are bracketed by surrounding nominal type accessors.
# They intentionally include neighbors. Keep a separate exact witness pass.
WINDOWS = {
    "chatgpt328": [(0x1B1F458, 0x1B50660), (0x27536E4, 0x2B545FC),
                   (0x2B73834, 0x2CB5DA8)],
    "chatgpt342": [(0x20E0038, 0x2114764), (0x2F84150, 0x32F3660),
                   (0x3312A04, 0x3460BA4)],
}
GATES = {"chatgpt328": 0xB228600, "chatgpt342": 0xB8A8080}
MODULES = ("ChatGPTFileLibrary", "ChatGPTImageLibrary", "ChatGPTSpace")
XPLAT = {"chatgpt328": 0xC4B1CC, "chatgpt342": 0xC213D0}


def adr(pc, ins):
    offset = (((ins >> 5) & 0x7ffff) << 2) | ((ins >> 29) & 3)
    if offset & 0x100000:
        offset -= 0x200000
    return (pc & ~4095) + (offset << 12) if ins >> 31 else pc + offset


class Audit:
    def __init__(self, app, image, xplat=False):
        self.app = app
        self.code = MachO(image)
        self.imp = Imports(image)
        self.u = self.imp.u32
        self.sections = {name: (va, va + size) for (seg, name), (va, size, off)
                         in self.code.sects.items() if va == off}
        self.xplat = xplat
        if self.imp.base or (not xplat and self.imp.cstr(GATES[app]) != "file_library_title"):
            raise ValueError("Expected the original thin framework for this profile")
        self.sels = {addr: "@" + name for name, addr in self.imp.selrefs().items()}
        self.stubs = {}
        for name, size in (("__stubs", 12), ("__objc_stubs", 32)):
            for pc in self.section(name, size):
                if name == "__stubs":
                    slot = adr(pc, self.u(pc)) + ((self.u(pc + 4) >> 10) & 4095) * 8
                    self.stubs[pc] = self.imp.binds[slot][0]
                else:
                    self.stubs[pc] = "@" + self.code.objc_stub_sel(pc)
        self.types = set()
        self.swift = set()
        # Title callers in the sidebar and Space screen also cover paths
        # outside the module intervals, such as the History cell view model.
        self.extra = ({0x151DD0C, 0x15F8A58, 0x27C75AC} if app == "chatgpt328"
                      else {0x16CFA58, 0x17BCBE0, 0x2FF2D08})
        if xplat:
            self.extra = set()
        self.witness_refs = {}
        self.extra_refs = {}
        self.cache = {}
        self.typerefs = {}
        self.descriptors()

    def rel(self, addr):
        return addr + struct.unpack_from("<i", self.imp.b, addr)[0]

    def section(self, name, stride=1):
        lo, hi = self.sections[name]
        return range(lo, hi, stride)

    def symbolic(self, pc):
        if pc not in self.section("__swift5_typeref"):
            return ()
        if pc in self.typerefs:
            return self.typerefs[pc]
        names = {}
        pos = pc
        while self.imp.b[pos] and pos - pc < 65536:
            code = self.imp.b[pos]
            if code < 0x18:
                slot = self.rel(pos + 1)
                if slot in self.imp.binds:
                    names[self.imp.binds[slot][0]] = pos
                pos += 5
            else:
                pos += 9 if code < 32 else 1
        self.typerefs[pc] = names
        return names

    def class_methods(self, ty):
        # Two non-generic class patterns used here. Skip other layouts,
        # including resilient superclasses. A singleton metadata record
        # adds 12 bytes just before the vtable or override table.
        flags = self.u(ty)
        base = ty + 44 + (12 if flags & 0x10000 else 0)
        if flags in (0x40000050, 0x40010050):
            count, stride = self.u(base), 12
        elif flags in (0x80000050, 0x80010050):
            count, stride = self.u(base + 4), 8
        else:
            if self.xplat:
                raise ValueError("Unexpected XPLAT class layout")
            return
        if count > 4096:
            raise ValueError("Unexpected class method count")
        for i in range(count):
            field = base + 12 + i * stride
            pc = self.rel(field)
            if pc in self.section("__text") and self.u(field):
                self.extra.add(pc)

    def descriptors(self):
        for ptr in self.section("__swift5_types", 4):
            ty = self.rel(ptr)
            if ty & 1:
                continue
            mod = self.rel(ty + 4)
            while not mod & 1 and self.u(mod) & 31 and self.u(mod + 4):
                mod = self.rel(mod + 4)
            if mod & 1 or self.u(mod) & 31:
                continue
            module = self.imp.cstr(self.rel(mod + 8))
            name = self.imp.cstr(self.rel(ty + 8))
            if self.xplat:
                if module != "OpenAIXPlat" or not name.startswith("ChatGPTLibraryRootScreen"):
                    continue
                self.extra.update(self.code.func(pc)[0] for pc in self.code.callers(self.rel(ty + 12)))
            elif not (module.startswith(MODULES)
                      or module == "ChatGPTHistory" and "Library" in name
                      or module == "ChatGPTHistoryInterface" and name == "HistorySelection"
                      or module == "ChatGPTAppSessionInterface" and name == "FileLibraryRoute"):
                continue
            self.types.add(ty)
            self.class_methods(ty)
            if self.u(ty + 12):
                self.extra.add(self.rel(ty + 12))
            if self.u(ty + 16):
                desc = self.rel(ty + 16)
                for j in range(self.u(desc + 12)):
                    field = desc + 20 + j * (self.u(desc + 8) >> 16)
                    if self.u(field):
                        self.extra_refs.update(self.symbolic(self.rel(field)))
        # For the selected types the external SwiftUI conformances are
        # nonconditional, with resilient witnesses. Also retain protocol
        # requirements themselves, including nullable layout descriptors.
        for ptr in self.section("__swift5_proto", 4):
            con = self.rel(ptr)
            if self.rel(con + 4) not in self.types:
                continue
            kind = self.imp.binds.get(self.rel(con) - 1, ("",))[0]
            external = "SwiftUI" in kind
            flags = self.u(con + 12)
            if not flags & 0x10000:
                continue
            start = con + 16 + (4 if flags & 0x40 else 0) + 12 * ((flags >> 8) & 255)
            if flags >> 24:
                if external:
                    raise ValueError("Unsupported conditional pack shape")
                continue
            for j in range(self.u(start)):
                req = start + 4 + 8 * j
                pc = self.rel(req + 4)
                slot = self.rel(req) - 1
                if slot in self.imp.binds:
                    refs = self.witness_refs if external else self.extra_refs
                    refs[self.imp.binds[slot][0]] = req
                if pc in self.section("__text") and self.u(req + 4):
                    (self.swift if external else self.extra).add(pc)
        pos, end = self.sections["__swift5_assocty"]
        while pos + 16 <= end:
            n, stride = self.u(pos + 8), self.u(pos + 12)
            owner = self.rel(pos)
            if self.imp.b[owner] == 1 and self.rel(owner + 1) in self.types:
                for i in range(n):
                    item = pos + 16 + i * stride
                    refs = self.witness_refs if self.imp.cstr(self.rel(item)) == "Body" else self.extra_refs
                    refs.update(self.symbolic(self.rel(item + 4)))
            pos += 16 + n * stride
        if self.xplat:
            if len(self.types) != 3 or XPLAT[self.app] not in self.types:
                raise ValueError("Expected three XPLAT screen classes")
            return
        for lo, hi in WINDOWS[self.app]:
            self.extra.update(self.code.fstarts[bisect_right(self.code.fstarts, lo):
                                               bisect_right(self.code.fstarts, hi)])

    def scan(self, start):
        if start in self.cache:
            return self.cache[start]
        lo, hi = self.code.func(start)
        targets, names = set(), {}
        text = self.section("__text")
        data = self.section("__data")
        typeref = self.section("__swift5_typeref")
        const, size, _ = self.code.sects["__TEXT", "__const"]
        async_data = range(const, const + size - 7)
        const, size, _ = self.code.sects["__DATA_CONST", "__const"]
        pointers = range(const, const + size - 7, 8)
        for pc in range(lo, hi, 4):
            a = self.u(pc)
            if a & 0x7c000000 == 0x14000000:  # B, BL
                t = pc + ((a & 0x1ffffff) - (a & 0x2000000)) * 4
            elif a & 0x9f000000 == 0x10000000:  # ADR (including closure addresses)
                t = adr(pc, a)
            elif a & 0x9f000000 == 0x90000000:  # ADRP + ADD or LDR
                b = self.u(pc + 4)
                if a & 31 != (b >> 5) & 31 or b & 0xffc00000 not in (0x91000000, 0xf9400000):
                    continue
                t = adr(pc, a) + ((b >> 10) & 4095) * (8 if b & 0x40000000 else 1)
            else:
                continue
            if t in self.stubs:
                names.setdefault(self.stubs[t], pc)
            elif t in text and not lo <= t < hi:
                target, _ = self.code.func(t)
                if target:
                    targets.add(target)
            elif t in self.imp.binds:
                symbol = self.imp.binds[t][0]
                names.setdefault(symbol, pc)
                # Array literals carry an additional relocation immediately
                # following the class pointer, not loaded via a separate ADRP.
                if symbol == "_$ss20__StaticArrayStorageCN":
                    if self.imp.binds.get(t + 8, ("",))[0] == "__swiftImmortalRefCount":
                        names.setdefault("__swiftImmortalRefCount", pc)
            elif t in self.sels:
                names.setdefault(self.sels[t], pc)
            elif t in typeref or t in data and self.u(t + 4) >> 16 == 65535:
                for symbol in self.symbolic(t if t in typeref else self.rel(t)):
                    names.setdefault(symbol, pc)
            elif t in async_data and t % 4 == 0 and self.u(t + 4) < 65536:
                # Possible Swift async function pointer + context size. A
                # relative word alone is not enough to identify a function.
                target = self.rel(t)
                if target in text and self.code.func(target)[0] == target:
                    targets.add(target)
            elif t in pointers:
                target = self.imp.tgt(t)
                if target and target in text and self.code.func(target)[0] == target:
                    targets.add(target)
        self.cache[start] = targets, names
        return targets, names

    def walk(self, broad=False):
        sites = {s: (-1, a) for s, a in self.witness_refs.items()}
        roots = self.swift
        if broad:
            sites.update({s: (-1, a) for s, a in self.extra_refs.items()})
            roots = roots | self.extra
        queue = deque((pc, 0) for pc in sorted(roots))
        seen = set()
        while queue:
            start, depth = queue.popleft()
            if start in seen:
                continue
            seen.add(start)
            children, names = self.scan(start)
            for symbol, pc in names.items():
                sites.setdefault(symbol, (depth, pc))
            queue.extend((child, depth + 1) for child in sorted(children - seen))
        return sites, len(seen)


def availability(scan, names, folder):
    requests = set()
    for n, _, lib in scan.imp.imports:
        if n in names and 0 < lib <= len(scan.imp.dylibs):
            path = scan.imp.dylibs[lib - 1][0]
            if path.startswith("/"):
                requests.add((n, path))
    exports = inventory(folder / "exports.jsonl.gz")
    meta = next(exports)
    # Original system imports, before the compat rewrite. App-local images
    # are neither providers nor fallback paths for these two-level imports.
    owner = "/App/ChatGPT"
    space = Namespace(owner, {owner: dict(loads=[], exports=[], aliases=[])}, exports)
    found = {(n, lib) for n, lib in requests if space.provider(space.target(owner, lib), n)}
    selectors = {s[1:] for s in names if s.startswith("@")}
    # Some generated components reference only Swift data and have no
    # selector at the direct sites. Include a control for inventory parsing.
    inv = objc_inventory(folder / "objc.tsv.gz", selectors | {"description"})
    return meta["build"], found, inv


def diff_methods(base, other, classes):
    for cls in sorted(classes & base.parents.keys()):
        new = other.inherited(cls)
        for (kind, sel), encoding in sorted(base.inherited(cls).items()):
            if new.get((kind, sel)) != encoding:
                yield cls, kind, sel


def verify_meta(a, verbose):
    """Recompute the simulator's S3 picks against the unmodified framework."""
    from library_metadata import selection
    expected, total = selection(a.app)
    records = a.section("__swift5_proto", 4)
    ids = []
    for i, ptr in enumerate(records):
        con = a.rel(ptr)
        ty = a.rel(con + 4)
        if ty not in a.types:
            continue
        proto = a.imp.binds.get(a.rel(con) - 1, ("",))[0]
        if proto not in ("_$s7SwiftUI4ViewMp", "_$s7SwiftUI12ViewModifierMp"):
            continue
        if a.u(con + 12) & (0x38 | (1 << 18)) or a.u(ty) & 0x80:
            continue
        if a.u(ty) & 31 not in (16, 17, 18) or not a.u(ty + 12):
            continue
        ids.append(i)
        if verbose:
            print(i, hex(con), hex(ty), a.imp.cstr(a.rel(ty + 8)))
    if len(records) != total or ids != expected:
        raise ValueError("Library S3 selection disagrees with the framework")
    print(a.app, "verified S3 ordinals", len(ids), "of", total)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--app", choices=WINDOWS, required=True)
    p.add_argument("--bundle", type=Path, required=True)
    p.add_argument("--inventory", type=Path, help="parent of os16-16.x/")
    p.add_argument("--verify-meta", action="store_true", help="only verify the CGF Library S3 ordinals")
    p.add_argument("--floor", type=Path, help="optional patched 16.2 comparison TSV for weak calls")
    p.add_argument("--verbose", action="store_true", help="all matched report row numbers, names, sites")
    p.add_argument("--xplat", action="store_true", help="check the separate Valdi component candidate")
    args = p.parse_args()
    if args.verify_meta:
        if args.xplat:
            p.error("--verify-meta is specific to CGF")
        verify_meta(Audit(args.app, args.bundle / "Frameworks/ChatGPT.framework/ChatGPT"), args.verbose)
        return
    if not args.inventory:
        p.error("--inventory is required for API checks")
    data = ROOT / "apps" / args.app / "data"
    report = {}
    image = "XPLAT" if args.xplat else "CGF"
    for i, row in enumerate((data / f"report_{image}.txt").read_text(encoding="utf8").splitlines(), 1):
        if row and not row.startswith("#"):
            kind, symbol = row.split("\t")
            report[symbol] = (i, kind)
    objc = []
    for row in (data / "objc_candidates.tsv").read_text(encoding="utf8").splitlines():
        if row.startswith("M\t"):
            objc.append(row.split("\t")[1:4])
    fw = "OpenAIXPlat" if args.xplat else "ChatGPT"
    cg = f"Frameworks/{fw}.framework/{fw}"
    a = Audit(args.app, args.bundle / cg, args.xplat)
    exact, n1 = a.walk()
    extended, n2 = a.walk(True)
    print(args.app, image, "types", len(a.types), "SwiftUI targets", len(a.swift),
          "functions", n1, n2)
    names = set(extended)
    classes = {n[14:] for n in names if n.startswith("_OBJC_CLASS_$_")}
    sels = {n for n in names if n.startswith("@")}
    print("classrefs", len(classes), "selectors", len(sels))
    for tag, pool in (("witness", exact.keys()), ("supplement", names - exact.keys())):
        matched = sorted((report[n][0], report[n][1], n) for n in pool if n in report)
        print(tag, len(matched), dict(Counter(k for _, k, _ in matched)))
        print("rows", " ".join(str(idx) for idx, _, _ in matched))
        if args.verbose:
            for idx, kind, n in matched:
                depth, site = (exact if n in exact else extended)[n]
                print(f"{tag}\t{idx}\t{kind}\t{depth}\t{site:#x}\t{n}")
    for cls, kind, selector in objc:
        key = "@" + selector
        if key in sels:
            depth, site = (exact if key in exact else extended)[key]
            print("candidate", "witness" if key in exact else "supplement", cls, kind, selector,
                  "classref" if cls in classes else "receiver?", depth, hex(site))
    if args.floor:
        with args.floor.open(encoding="utf8") as f:
            rows = list(csv.DictReader(f, delimiter="\t"))
        lost = [x for x in rows if x["strength"] == "W" and x["change"] == "lost"]
        print("lost weak", len(lost), dict(Counter(x["binary"].split("/")[-1] for x in lost)))
        missing = {x["symbol"] for x in rows if x["binary"] == cg and x["change"] == "missing_both"}
        print(image, "nulls on both", len(names & missing), "report", len(names & missing & report.keys()))
        if args.verbose:
            for x in lost:
                print("lost-weak", x["binary"].split("/")[-1], x["symbol"])
            for n in sorted(names & missing):
                print("null", hex(extended[n][1]), n)
    build, baseline, inv = availability(a, names, args.inventory / "os16-16.4")
    print("16.4", build, "resolved original symbols", len(baseline))
    for os in ("16.2", "16.1", "16.0"):
        build, found, old = availability(a, names, args.inventory / ("os16-" + os))
        missing = {n for n, _ in baseline - found}
        print(os, build, "original delta", len(missing), "in report", len(missing & report.keys()))
        print("rows", " ".join(str(i) for i in sorted(report[n][0] for n in missing if n in report)))
        for n in sorted(missing - report.keys()):
            print("outside report", n)
        for row in diff_methods(inv, old, a.imp.class_imports().keys()):
            if "@" + row[2] not in sels:
                continue
            print("method delta" if row[0] in classes else "other receivers", *row)
        print("lost classes", sorted((classes & inv.parents.keys()) - old.parents.keys()))
        old_sel = {s for methods in old.methods.values() for _, s in methods}
        new_sel = {s for methods in inv.methods.values() for _, s in methods}
        print("lost selectors", sorted(s for s in new_sel - old_sel if "@" + s in sels))
        print("SPI changes", [(s, inv.symbols[s], old.symbols.get(s)) for s in inv.symbols
                              if inv.symbols[s] != old.symbols.get(s)], "layout equal", old.layout == inv.layout)


if __name__ == "__main__":
    main()

