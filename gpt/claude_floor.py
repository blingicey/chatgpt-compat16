"""Compare all three device libraries with prior runs, or inspect app ObjC deltas locally."""
import argparse
from collections import Counter
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools import app_profile, os16_floor, os16_objc


def build(path):
    images = os16_floor.compat_images(path)
    exports = {name: set(lib["exports"]) | {row[0] for row in lib["aliases"]}
               for name, lib in images.items()}
    stubs = set(re.findall(r'^\s*\.globl\s+"([^"]+)"',
                           (path / "stubs.s").read_text(encoding="utf8"), re.M))
    return exports, stubs


def compare(device, parents):
    current, traps = build(device)
    failed = False
    for name, symbols in current.items():
        print(Path(name).name, len(symbols))
    for folder in parents:
        before, old_traps = build(folder)
        for name, names in before.items():
            removed = names - current[name]
            regressions = (names - old_traps) & traps if name.endswith("/libGPTCompat16.dylib") else set()
            print(folder.parents[1].name, Path(name).name, len(names),
                  "removed", len(removed), "new traps on old implementations", len(regressions))
            for sym in sorted(removed | regressions):
                print("removed" if sym in removed else "regression", sym)
            failed |= bool(removed | regressions)
    return failed


def inspect(bundle, inventories):
    # Collect names from the actual selected Mach-Os. Do not distribute the
    # application selector list or confuse matching names with message sends.
    config = app_profile.profile("claude")
    refs = os16_objc.References()
    for key, rel in app_profile.binaries(config).items():
        image = os16_objc.MachO(bundle / rel)
        classes, selectors = image.class_imports(), image.selrefs()
        print(key, "classes", len(classes), "selectors", len(selectors))
        refs.classes.update(classes)
        refs.selectors.update(selectors)
        refs.protocols.update(p["name"] for p in image.protocols())
    baseline, floor = (os16_objc.read(path, refs.selectors) for path in inventories)
    print("system inventories", baseline.version, floor.version)
    print("class imports", len(refs.classes), "distinct selectors", len(refs.selectors))
    for inv in (baseline, floor):
        common = refs.classes & inv.parents.keys()
        print(inv.version, "classes", len(common),
              "matched selectors", len({s for methods in inv.methods.values() for _, s in methods}),
              "methods", sum(len(inv.inherited(c)) for c in common))
    counts = Counter()
    for row in os16_objc.changes(refs, baseline, floor):
        counts[row[0]] += 1
        if not row[0].endswith("-unseen-both"):
            print(*row, sep="\t")
    print(dict(counts))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", type=Path)
    parser.add_argument("--parents", nargs="+", type=Path)
    parser.add_argument("--bundle", type=Path)
    parser.add_argument("--objc", nargs=2, type=Path, metavar=("BASELINE", "FLOOR"))
    args = parser.parse_args()
    if bool(args.bundle) != bool(args.objc) or bool(args.device) != bool(args.parents):
        parser.error("Use --bundle with --objc or --device with --parents")
    if args.bundle:
        inspect(args.bundle, args.objc)
    if args.device:
        raise SystemExit(int(compare(args.device, args.parents)))
