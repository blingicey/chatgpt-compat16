"""Compare two system-only os16_objc.sh inventories against our device dylibs.

python3 tools/os16_objc.py <16.4/objc.tsv.gz> <16.2/objc.tsv.gz> <iphoneos>
Optional --logs <16.4/stderr.txt> <16.2/stderr.txt> extracts live rule offsets.
Method deltas are review candidates, not evidence of a message send or crash.
"""
import argparse
from dataclasses import dataclass, field
import gzip
from pathlib import Path
import re

if __package__:
    from .objc_gap import MachO
else:
    from objc_gap import MachO


@dataclass
class References:
    classes: set = field(default_factory=set)
    protocols: set = field(default_factory=set)
    selectors: set = field(default_factory=set)
    receivers: set = field(default_factory=set)


def references(directory):
    refs = References()
    for name in ("libGPTCompat16", "libswiftObservation", "libswiftSynchronization"):
        image = MachO(directory / (name + ".dylib"))
        refs.classes.update(image.class_imports())
        refs.selectors.update(image.selrefs())
        refs.protocols.update(p["name"] for p in image.protocols())
    if not refs.selectors or not refs.classes:
        raise ValueError("no ObjC references decoded from compat libraries")
    # Include classes of returned objects without a class import, and literal
    # lookups that the compiler doesn't emit into __objc_selrefs.
    root = Path(__file__).resolve().parents[1]
    for path in [*root.joinpath("shim").glob("*"), root / "vendor/Observation/obs_support.c"]:
        if path.suffix not in (".m", ".swift", ".c") or path.stem.startswith("T_"):
            continue
        src = path.read_text(encoding="utf-8")
        refs.receivers.update(re.findall(r"\b(?:_?UI|NS|CA|CUI)[A-Z]\w+", src))
        refs.selectors.update(re.findall(r'(?:NSSelectorFromString|sel_registerName)\(@?"([\w:]+)"', src))
        if path.name in ("ObjC17.m", "Private16.m", "Glyph16.m"):
            refs.selectors.update(re.findall(r'"([_a-z][\w:]*)"', src))
    return refs


@dataclass
class Inventory:
    version: str = ""
    parents: dict = field(default_factory=dict)
    methods: dict = field(default_factory=dict)
    protocols: set = field(default_factory=set)
    symbols: dict = field(default_factory=dict)
    layout: dict = field(default_factory=dict)

    def inherited(self, cls):
        """Effective methods. Moving an implementation to a superclass is not a gap."""
        seen, resolved = set(), {}
        while cls and cls not in seen:
            seen.add(cls)
            for key, encoding in self.methods.get(cls, {}).items():
                resolved.setdefault(key, encoding)
            cls = self.parents.get(cls)
        return resolved


def read(path, selectors):
    inv = Inventory()
    with gzip.open(path, "rt", encoding="utf-8") as f:
        for row in f:
            t = row.rstrip("\n").split("\t")
            if t == ["DONE"]:
                break
            if t[0] == "V":
                inv.version = t[1]
            elif t[0] == "C":
                inv.parents[t[1]] = t[2]
            elif t[0] == "P":
                inv.protocols.add(t[1])
            elif t[0] == "M" and t[3] in selectors:
                inv.methods.setdefault(t[1], {}).setdefault((t[2], t[3]), t[4])
            elif t[0] == "D":
                inv.symbols[t[1]] = int(t[2])
            elif t[0] == "L":
                inv.layout[t[1]] = t[2]
        else:
            raise ValueError(f"{path}: missing DONE")
    if not (inv.version and inv.symbols and inv.layout and inv.protocols
            and "NSObject" in inv.parents and "UIScrollView" in inv.parents and inv.methods):
        raise ValueError(f"{path}: incomplete inventory")
    return inv


def changes(refs, base, floor):
    if base.symbols.keys() != floor.symbols.keys() or base.layout.keys() != floor.layout.keys():
        raise ValueError("different probes, regenerate both inventories")
    for name in sorted(refs.classes - floor.parents.keys()):
        yield ("class" if name in base.parents else "class-unseen-both", name)
    for name in sorted(refs.protocols - floor.protocols):
        yield ("protocol" if name in base.protocols else "protocol-unseen-both", name)
    for name, old in sorted(base.symbols.items()):
        new = floor.symbols[name]
        if not old or not new:
            yield ("dlsym", name, old, new)
    for name, old in sorted(base.layout.items()):
        yield ("layout", name, old, floor.layout[name])
    # Include selectors lost across the entire loaded runtime even when the
    # concrete receiver is returned by another framework or an opaque factory.
    def all_selectors(inv):
        return {sel for methods in inv.methods.values() for _, sel in methods}
    for name in sorted(all_selectors(base) - all_selectors(floor)):
        yield ("selector-candidate", name)
    private = {"_setAutomaticContentOffsetAdjustmentEnabled:", "_updateScrollAnimationForChangedTargetOffset:"}
    for name in sorted(private & refs.selectors):
        key = ("-", name)
        yield ("private", "UIScrollView", *key, base.inherited("UIScrollView").get(key),
               floor.inherited("UIScrollView").get(key))
    for cls in sorted((refs.classes | refs.receivers) & base.parents.keys()):
        if cls not in floor.parents:
            if cls not in refs.classes:
                yield ("receiver-candidate", cls)
            continue
        found = floor.inherited(cls)
        for key, old in sorted(base.inherited(cls).items()):
            new = found.get(key)
            if old != new and not (cls == "UIScrollView" and key[1] in private):
                yield ("method-candidate", cls, *key, old, new)


def live_rules(path):
    """Summarize ObsDyn.swift's actual reflection and chosen input, not guessed struct offsets."""
    seen = set()
    with path.open(encoding="utf-8", errors="replace") as f:
        for line in f:
            match = re.search(r"\[obs\] rule (.+?) fields=\[(.*)\] -> (-?\d+)", line)
            if match:
                rule, fields, offset = match.groups()
                keys = re.findall(r"(\w+@\d+):AttributeGraph\.Attribute<", fields)
                seen.add((rule.split("<", 1)[0], ",".join(keys), offset))
    return sorted(seen)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("baseline", type=Path)
    p.add_argument("floor", type=Path)
    p.add_argument("iphoneos", type=Path)
    p.add_argument("--logs", type=Path, nargs=2)
    args = p.parse_args()
    refs = references(args.iphoneos)
    base, floor = [read(path, refs.selectors) for path in (args.baseline, args.floor)]
    print(f"baseline={base.version} floor={floor.version}")
    print(f"classes={len(refs.classes)} protocols={len(refs.protocols)} "
          f"selector candidates={len(refs.selectors)} dlsym={len(base.symbols)}")
    for row in changes(refs, base, floor):
        print(*row, sep="\t")
    if args.logs:
        for tag, path in zip(("baseline", "floor"), args.logs):
            rules = live_rules(path)
            print(tag, "observed rule layouts", len(rules))
            for row in rules:
                print(tag, *row, sep="\t")


if __name__ == "__main__":
    main()
