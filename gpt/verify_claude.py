"""Check the Claude profile offline, optionally against a merged build artifact.

python gpt/verify_claude.py
python gpt/verify_claude.py --device build/iphoneos
No app, SDK, network or external packages required.
"""
import argparse
import csv
import re
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROFILE = ROOT / "apps" / "claude"
DATA = PROFILE / "data"


def check(ok, message):
    if not ok:
        raise ValueError(message)


def lines(path):
    return [line.split("\t") for line in path.read_text(encoding="utf-8-sig").splitlines()
            if line and not line.startswith("#")]


def profile():
    env = (PROFILE / "app.env").read_text(encoding="utf8")
    bins = dict(item.split("=", 1) for item in re.search(r'^BINARIES="([^"]+)"', env, re.M)[1].split())
    check(set(bins) == {"MAIN", "GMAPS", "BRIDGE", "LINK"}, "Review the set of packaged images")
    with (ROOT / "gpt" / "claude_classification.tsv").open(encoding="utf8", newline="") as source:
        rows = list(csv.DictReader(source, delimiter="\t"))
    audit = {(r["binary"], r["symbol"]): r for r in rows}
    check(len(audit) == len(rows), "Duplicate classification row")
    expected = set()
    union = {}
    for image in bins:
        gen = lines(DATA / f"genuine_{image}.tsv")
        rel = lines(DATA / f"relocated_{image}.tsv")
        entries = lines(DATA / f"report_{image}.txt")
        targets = {s: kind for kind, s in entries}
        check(len(targets) == len(entries), f"Duplicate report entry in {image}")
        check(len({r[-1] for r in gen + rel}) == len(gen + rel), f"Duplicate bind in {image}")
        check(set(targets) <= {r[-1] for r in gen}, f"Stale report for {image}")
        for w, lib, dest, s in gen + rel:
            key = image, s
            if dest and key not in audit:
                continue  # already relocated in the raw scan
            expected.add(key)
            r = audit[key]
            check((r["bind"], r["library"]) == (w, lib.split("/")[-1]), key)
            check(r["report"] == targets.get(s, "-"), key)
            check((r["decision"] == "RELOCATED") == bool(dest), key)
            check(bool(r["api_family"]) and bool(r["evidence_or_limit"]), key)
            if r["priority"] == "P3":
                check(w == "W" and "0x" in r["evidence_or_limit"] + r["local_check"], key)
            if r["decision"] == "NULL":
                check(r["report"] not in ("F", "A"), key)
            if "Synchronization" in lib and "Atomic" in s:
                check(s in targets, f"Atomic incorrectly skipped by patch_bin: {s}")
            if s in targets:
                check(union.setdefault(s, targets[s]) == targets[s], key)
    check(expected == audit.keys(), "Unknown classification rows")
    print(f"{len(rows)} rows, {len({s for _, s in audit})} names, targets {dict(Counter(union.values()))}")
    return rows, union


def check_device(folder, rows, targets):
    exports = set((folder / "exported.txt").read_text(encoding="utf8").splitlines())
    stubs = set(re.findall(r'^\s*\.globl\s+"([^"]+)"',
                           (folder / "stubs.s").read_text(encoding="utf8"), re.M))
    required = {s for s, k in targets.items() if k in ("F", "A")}
    real = {r["symbol"] for r in rows if r["priority"] in ("P0", "P1")
            or r["decision"] == "ALIAS" or r["preview"] in ("s13", "direct")}
    missing = (required | real) - exports
    traps = real & stubs
    skipped = {r["symbol"] for r in rows if r["decision"] == "NULL"} & exports
    print(f"missing={len(missing)} critical stubs={len(traps)} "
          f"unexpected NULL replacements={len(skipped)} all Claude F/A stubs={len(required & stubs)}")
    for label, items in [("missing", missing), ("trap", traps), ("review NULL", skipped)]:
        for symbol in sorted(items):
            print(label, symbol)
    if missing or traps or skipped:
        raise SystemExit('Review merged bindings before running Claude')


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", type=Path, help="iphoneos directory with exported.txt and stubs.s")
    args = parser.parse_args()
    records, union = profile()
    if args.device:
        check_device(args.device, records, union)
