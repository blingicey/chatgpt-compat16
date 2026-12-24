"""Check real CI output against the fixed input inventory, not against nm alone.
python gpt/check_exports.py build/iphoneos
Exit 1 for any missing strong entry, including ObjC class work owned by
the other team. --local-scope only checks the G_* package. No file writes.
"""
import argparse
import csv
import re
from collections import Counter
from pathlib import Path


def scope(row):
    s = row["symbol"]
    if row["strength"] == "WEAK":
        return "weak"
    if row["kind"] == "objc_class":
        return "objc"
    # Original protocols still supplied by iOS 16. Never manufacture
    # references to requirements outside their descriptor ranges.
    if s in {"_$s7FailureScITl", "_$s7FailureSciTl", "_$sScI7FailureScI_s5ErrorTn"}:
        return "null-bridge"
    if s.endswith("Tq") and (row["framework"] in ("libswiftCore.dylib", "libswift_Concurrency.dylib", "SwiftUI")
                             or s == "_$s10AppIntents0A6IntentP14isDiscoverableSbvgZTq"):
        return "null-requirement"
    return "local"


def plan(row):
    """Source ownership only. Never infer that an implementation was linked."""
    owner = scope(row)
    if owner != "local":
        return owner
    s, module = row["symbol"], row["framework"]
    if module == "libswiftCore.dylib":
        if "Int128" in s:
            return "G_Codable"
        if "RangeSet" in s:
            return "G_RangeSet"
        if s == "_$ss5NeverOSEsWP":
            return "G_Never"
    if module == "_MapKit_SwiftUI":
        if s.startswith("_$s15_MapKit_SwiftUI0A14CameraPositionV"):
            return "G_MapPosition"
        if s.startswith(("_$s15_MapKit_SwiftUI0A0V", "_$s7SwiftUI7ForEach")) or "ContentView" in s:
            return "G_MapView"
        if any(name in s for name in ("TupleA7Content", "0A7Content", "Polyline", "Annotation")):
            return "G_MapContent"
        return "G_MapCamera"
    if module == "SwiftUI":
        return "G_ButtonBorder" if "ButtonBorder" in s else "G_Layout"
    if module == "AppIntents":
        return "G_Resolver" if "ResolverSpecificationBuilder" in s else "G_AppIntents"
    if module == "StoreKit":
        return "G_Storefront" if "TransactionV10storefront" in s else "G_StoreKit"
    if module == "Foundation":
        return "G_Calendar" if "CalendarV9Component" in s else "G_Date"
    if module == "Charts":
        return "G_ChartTuple" if "BuilderTuple" in s else "G_Charts"
    if module == "UIKit":
        return "G_TextItem" if "UITextItem" in s else "G_Zoom"
    return "G_" + {
        "Accessibility": "Announcement", "Accelerate": "vImage", "libc++.1.dylib": "cxx",
        "JavaScriptCore": "JavaScriptCore", "CoreTransferable": "Transfer",
        "PencilKit": "Pencil", "AuthenticationServices": "Passkey",
        "libswiftPassKit.dylib": "ApplePay", "HealthKit": "HealthKit",
    }[module]


def inventory():
    with Path(__file__).with_name("missing_classified.tsv").open(encoding="utf8", newline="") as f:
        rows = list(csv.DictReader(f, delimiter="\t"))
    if len({row["symbol"] for row in rows}) != len(rows):
        raise ValueError("duplicate inventory symbols")
    return rows


def check(directory, rows):
    def read(filename):
        return (directory / filename).read_text(encoding="utf8")
    exports = set(read("exported.txt").split())
    traps = set(re.findall(r'^\s*\.globl\s+"([^"]+)"', read("stubs.s"), re.M))
    missing = set(read("missing_data.txt").split())
    if missing & exports:
        raise ValueError("mixed artifacts: missing_data intersects exported.txt")
    for r in rows:
        s = r["symbol"]
        state = "trap" if s in traps else "absent" if s in missing or s not in exports else "exported"
        owner = scope(r)
        # A missing export alone is ambiguous. Require positive evidence
        # that the build listed each reserved descriptor as an empty slot.
        if owner.startswith("null-") and (state != "absent" or s not in missing):
            state = "review-descriptor"
        yield owner, state, r


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--local-scope", action="store_true")
    parser.add_argument("--summary", action="store_true")
    args = parser.parse_args()
    results = list(check(args.directory, inventory()))
    failures = []
    for owner, state, row in results:
        if state == "review-descriptor" or (state != "exported" and
                (owner == "local" or (owner == "objc" and not args.local_scope))):
            failures.append((owner, state, row["symbol"]))
    for group, count in sorted(Counter((o, s, r["target"]) for o, s, r in results).items()):
        print(*group, count, sep="\t")
    if not args.summary:
        for failure in failures:
            print(*failure, sep="\t")
    print("failures", len(failures))
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
