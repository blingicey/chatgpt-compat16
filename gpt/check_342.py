"""Compare a build with the original 328 device artifact and report unresolved profile imports."""
import argparse
from pathlib import Path
import re
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from tools.app_profile import ROOT, binaries, profile
from gpt.check_exports import inventory, scope


def output(directory):
    def read(name):
        return (directory / name).read_text(encoding="utf8")
    exports = set(read("exported.txt").split())
    traps = set(re.findall(r'^\s*\.globl\s+"([^"]+)"', read("stubs.s"), re.M))
    return exports, traps, set(read("missing_exports.txt").split()), set(read("missing_data.txt").split())


def targets(app):
    cfg = profile(app)
    folder = ROOT / cfg["APP_DATA"]
    text = "\n".join((folder / f"report_{key}.txt").read_text(encoding="utf8") for key in binaries(cfg))
    return set(re.findall(r"^[FA]\t(\S+)$", text, re.M)), set(re.findall(r"^D\t(\S+)$", text, re.M))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--baseline", type=Path, help="51898727447 iphoneos artifact")
    args = parser.parse_args()
    exports, traps, missing, null = output(args.directory)
    old_f, old_d = targets("chatgpt328")
    new_f, new_d = targets("chatgpt342")
    print("exports", len(exports), "missing", len(missing), "traps", len(traps), "NULL", len(null))
    print("342 F/A", len(new_f), "D", len(new_d), "new F/A", len(new_f - old_f), "new D", len(new_d - old_d))
    failures = {
        "missing export": missing | ((old_f | new_f) - exports),
        "trap": traps & (old_f | new_f),
        "unaccounted data": (old_d | new_d) - exports - null,
    }
    if args.baseline:
        old_exports, old_traps, _, old_null = output(args.baseline)
        failures["removed export"] = old_exports - exports
        failures["328 changed trap"] = (old_traps ^ traps) & old_f
        failures["328 new NULL"] = (null - old_null) & old_d
    # Weak imports not listed as targets also include availability-guarded functions.
    folder = ROOT / profile("chatgpt342")["APP_DATA"]
    strong = {line.split("\t")[-1] for path in folder.glob("genuine_*.tsv")
              for line in path.read_text(encoding="utf-8-sig").splitlines() if line.startswith("S\t")}
    # check_exports.py also requires positive NULL evidence for each descriptor.
    reserved = {r["symbol"] for r in inventory() if scope(r).startswith("null-")}
    failures["unresolved strong data"] = (new_d & strong) - exports - reserved
    for name, symbols in failures.items():
        print(name, len(symbols))
        for symbol in sorted(symbols):
            print("  ", symbol)
    return int(any(failures.values()))


if __name__ == "__main__":
    sys.exit(main())
