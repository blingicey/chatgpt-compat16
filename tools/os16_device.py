"""Evidence for libSystem re-exports that lead outside Simulator RuntimeRoot.

--merge adds unresolved libSystem names from one or more preliminary floor
reports to the small simulator probe list. --tbd independently checks that
list against a device SDK's multi-document arm64-ios libSystem.B.tbd.
"""
import argparse
from collections import Counter
import csv
from pathlib import Path
import re


SYSTEM = "/usr/lib/libSystem.B.dylib"
LIST = Path(__file__).with_name("os16_libsystem.txt")


def version(v):
    return v[:-2] if re.fullmatch(r"16\.\d+\.0", v) else v


def probes(paths):
    result = {}
    for path in paths:
        lines = path.read_text(encoding="utf8").splitlines()
        if len(lines) < 3 or lines[-1] != "DONE":
            raise ValueError(f"Incomplete simulator probe: {path}")
        lib, runtime, build = lines[0].split("\t")
        if lib != "libSystem.B" or not build or not re.fullmatch(r"16\.\d+", version(runtime)):
            raise ValueError(f"Invalid probe metadata: {path}")
        rows = result.setdefault((version(runtime), build), {})
        for line in lines[1:-1]:
            symbol, first, first_lib, scope, scope_lib = line.split("\t")
            if not symbol.startswith("_") or first not in ("0", "1") or scope not in ("0", "1"):
                raise ValueError(f"Invalid probe record: {path}")
            item = (first_lib if first == "1" else "", scope_lib if scope == "1" else "")
            if rows.setdefault(symbol, item) != item:
                raise ValueError(f"Conflicting probes for {runtime} {build} {symbol}")
    return result


def host_reexports(images):
    """Only these three terminal Mach-Os live on the host, outside RuntimeRoot."""
    providers = set()
    for group in ("kernel", "platform", "pthread"):
        stem = "/usr/lib/system/libsystem_sim_" + group
        name = "libsystem_" + group + ".dylib"
        chain = [SYSTEM, stem + ".dylib", stem + "_host.dylib", "/usr/lib/system/" + name]
        if chain[-1] not in images and all(b in images.get(a, {}).get("reexports", ())
                                           for a, b in zip(chain, chain[1:])):
            providers.add(name)
    return providers


def probe_match(row, terminals):
    first_lib, scope_lib = row
    if first_lib:
        return first_lib, "dlsym:RTLD_FIRST"
    # An ordinary handle can also find a non-reexported dependency. Only
    # accept dladdr evidence at the end of a verified re-export chain.
    if scope_lib in terminals:
        return scope_lib, "dlsym:scope+host-reexport"
    return None


def device_exports(path):
    """Parse only the target-scoped lists needed for arm64-ios libSystem.B."""
    documents = {}
    for doc in re.split(r"^--- !tapi-tbd\s*$", path.read_text(encoding="utf8"), flags=re.M)[1:]:
        name = re.search(r"^install-name:\s*'([^']+)'", doc, re.M)
        if not name:
            raise ValueError(f"Unsupported TAPI install-name in {path}")
        children, exports = set(), set()
        for section in re.split(r"(?=^[a-z-]+:)", doc, flags=re.M):
            key = section.partition(":")[0]
            if key not in ("exports", "reexports", "reexported-libraries"):
                continue
            for group in re.split(r"^  - targets:\s*", section, flags=re.M)[1:]:
                targets, _, body = group.partition("]")
                if "arm64-ios" not in [s.strip() for s in targets.lstrip("[").split(",")]:
                    continue
                for field, values in re.findall(r"([\w-]+):\s*\[([^\]]*)\]", body):
                    names = {s.strip().strip("'\"") for s in values.split(",") if s.strip()}
                    if key == "reexported-libraries" and field == "libraries":
                        children.update(names)
                    if key in ("exports", "reexports") and field in ("symbols", "weak-symbols", "thread-local-symbols"):
                        exports.update(names)
        documents[name[1]] = children, exports
    pending, visited, providers = [SYSTEM], set(), {}
    while pending:
        lib = pending.pop()
        if lib in visited:
            continue
        visited.add(lib)
        if lib not in documents:
            raise ValueError(f"No TAPI document for {lib}")
        children, exports = documents[lib]
        pending.extend(sorted(children))
        for symbol in exports:
            providers.setdefault(symbol, lib)
    return providers


def merge(names, paths):
    for path in paths:
        with path.open(encoding="utf8", newline="") as f:
            for r in csv.DictReader(f, delimiter="\t"):
                if (r["library"] == SYSTEM and r["symbol"]
                        and (not r["baseline_provider"] or not r["floor_provider"])):
                    if not re.fullmatch(r"_[A-Za-z0-9_$.]+", r["symbol"]):
                        raise ValueError(f"Unexpected libSystem name: {r['symbol']!r}")
                    names.add(r["symbol"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--merge", type=Path, nargs="+")
    parser.add_argument("--tbd", type=Path)
    args = parser.parse_args()
    names = set(LIST.read_text(encoding="ascii").splitlines())
    if args.merge:
        before = len(names)
        merge(names, args.merge)
        if len(names) > before:
            with LIST.open("w", encoding="ascii", newline="\n") as out:
                print(*sorted(names), sep="\n", file=out)
        print(f"Probe list {before} -> {len(names)}")
    if args.tbd:
        providers = device_exports(args.tbd)
        print(args.tbd, "arm64-ios", len(names), "symbols")
        for name, n in sorted(Counter(providers[s] for s in names if s in providers).items()):
            print(name, n)
        missing = names - providers.keys()
        print("missing", len(missing), *sorted(missing))
        raise SystemExit(int(bool(missing)))
