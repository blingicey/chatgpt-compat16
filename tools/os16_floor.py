"""Check arm64 binds after patching a profile, against two runtime inventories.

python tools/os16_floor.py --app chatgpt328 --bundle path/to/ChatGPT.app \
  --compat path/to/iphoneos --baseline 16.4/exports.jsonl.gz --floor 16.2/exports.jsonl.gz

--compat accepts either a directory containing the three device dylibs or
compat.jsonl.gz from build.yml. --floor can take multiple inventories. Only
temporary files below .ci/local/ are patched. Differences and unresolved
binds go to a TSV per runtime there. Pass --libsystem with libsystem.tsv
from each corresponding simulator to include verified host re-exports.
"""
import argparse
import csv
import filecmp
import gzip
import json
from pathlib import Path
import plistlib
import posixpath
import re
import subprocess
import sys
import tempfile
from collections import Counter, defaultdict, deque
from typing import NamedTuple

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from gpt import check_exports
from tools import app_profile, compat_plist, os16_device, os16_macho


ROOT = app_profile.ROOT
LIBS = tuple(name + ".dylib" for name in os16_macho.COMPAT)
APP = "/App/"  # virtual paths, independent of the host file system
# Independently bound the original strong imports allowed to become NULL.
# patch_bin.NULL_EXACT covers defaults of unavailable executor requirements.
NULL_DEFAULTS = {
    "_$sScFsE7enqueueyys3JobVnF", "_$sScFsE7enqueueyyScJF",
    "_$sScfsE31isSameExclusiveExecutionContext5otherSbx_tF", "_$sScfsE13checkIsolatedyyF",
}


def inventory(path):
    with gzip.open(path, "rt", encoding="utf8") as f:
        meta = json.loads(next(f))
        if meta.get("format") != 1:
            raise ValueError(f"Unsupported inventory format: {path}")
        yield meta
        for line in f:
            yield json.loads(line)


def scan(path):
    image = os16_macho.scan(path)
    if not image or "imports" not in image:
        raise ValueError(f"Cannot inspect arm64 imports: {path}")
    return image


def compat_images(path):
    if path.is_dir():
        rows = [scan(path / lib) for lib in LIBS]
        for lib, image in zip(LIBS, rows):
            if image["id"] != "@rpath/" + lib:
                raise ValueError(f"Unexpected install name for {lib}: {image['id']}")
    else:
        rows = inventory(path)
        if next(rows).get("platform") != "iphoneos":
            raise ValueError("Expected an iphoneos compatibility inventory")
        rows = list(rows)
    expected = {"@rpath/" + lib for lib in LIBS}
    if len(rows) != len(expected) or {img["id"] for img in rows} != expected:
        raise ValueError("Expected exactly the three compatibility libraries")
    return {APP + "Frameworks/" + img["id"].split("/")[-1]: img for img in rows}


def inputs(config, bundle, compat, work, *, patched_dir=None):
    """Model make_ipa.ps1. PlugIns, Extensions and Watch are omitted."""
    compat_plist.app_version((bundle / "Info.plist").read_bytes(), config)
    data = ROOT / config["APP_DATA"]
    images = compat_images(compat)
    with tempfile.TemporaryDirectory(dir=work) as tmp:
        for key, rel in app_profile.binaries(config).items():
            patched = Path(tmp, key + ".patched")
            report = Path(tmp, "report_" + key + ".txt")
            subprocess.run([sys.executable, ROOT / "tools/patch_bin.py", bundle / rel, patched,
                            data / f"genuine_{key}.tsv", data / f"relocated_{key}.tsv",
                            "--report", report], check=True, stdout=subprocess.DEVNULL)
            if report.read_text(encoding="utf8") != (data / report.name).read_text(encoding="utf8"):
                raise ValueError(f"Regenerate stale {data / report.name} with patch_bin.py")
            if patched_dir is not None and not filecmp.cmp(patched, patched_dir / patched.name, shallow=False):
                raise ValueError(f"{patched.name} does not match {config['APP_ID']} source and current profile")
            image = scan(patched)
            source = scan(bundle / rel)
            original = source["imports"]
            if len(original) != len(image["imports"]):
                raise ValueError(f"Cannot align chained imports for {rel}")
            image["downgraded"] = {(lib, sym) for before, (strength, lib, sym)
                                   in zip(original, image["imports"])
                                   if before[0] == "S" and strength == "W"}
            image["renamed"] = [(before[2], *after) for before, after in zip(original, image["imports"]) if before[2] != after[2]]
            system = "/System/Library/Frameworks/"
            now = {lib for lib, _ in image["loads"]}
            image["searched"] = sorted(lib[len(system):] for lib, _ in source["loads"]
                                       if lib.startswith(system) and "@rpath/" + lib[len(system):] in now)
            images[APP + rel] = image

    frameworks = bundle / "Frameworks"
    omitted = set(config.get("OMIT_FRAMEWORKS", "").split())
    def kept(path):
        return path.relative_to(frameworks).parts[0] not in omitted
    embedded = [path for path in frameworks.rglob("*.dylib") if kept(path)]
    for directory in frameworks.rglob("*.framework"):
        if not kept(directory):
            continue
        info = plistlib.loads((directory / "Info.plist").read_bytes())
        embedded.append(directory / info["CFBundleExecutable"])
    for path in sorted(embedded):
        name = APP + path.relative_to(bundle).as_posix()
        if name not in images:
            images[name] = scan(path)
    return images


class Need(NamedTuple):
    owner: str
    strength: str
    library: str
    symbol: str  # empty for a dependency load command


class Answer(NamedTuple):
    provider: str
    alternatives: str = ""
    evidence: str = ""


def requirements(images):
    unique = set()
    for name, image in images.items():
        for lib, strength in image["loads"]:
            unique.add(Need(name, strength, lib, ""))
        for strength, lib, symbol in image["imports"]:
            unique.add(Need(name, strength, lib, symbol))
    if any(n.strength not in ("S", "W") for n in unique):
        raise ValueError("Unknown import strength")
    return sorted(unique)


def expand(path, owner, main):
    base, _, rest = path.partition("/")
    if base in ("@executable_path", "@loader_path"):
        origin = main if base == "@executable_path" else owner
        return posixpath.normpath(posixpath.join(posixpath.dirname(origin), rest))
    return path


class Namespace:
    """Resolve in the named image, following trie aliases and whole dylib re-exports."""
    def __init__(self, main, images, system):
        self.main = main
        self.images = dict(images)
        self.paths = {}
        for image in system:
            name = image["id"]
            if not name or name in self.images:
                raise ValueError(f"Empty or duplicate install name: {name!r}")
            self.images[name] = image
            for alias in image.get("paths", ()):
                self.paths[alias] = name
        self.paths.update({name: name for name in self.images})
        self.symbols = {}
        self.aliases = {}
        for name, image in self.images.items():
            self.symbols[name] = set(image["exports"])
            self.aliases[name] = {sym: (lib, other or sym) for sym, lib, other in image["aliases"]}
        # Current image first, followed by its loader chain. Also inspect
        # packaged frameworks that may be loaded later via dlopen.
        self.rpaths = {}
        self.deps = {}
        self.walk(main)
        for name in images:
            self.walk(name)
        self.loaded = {}

    def target(self, owner, lib):
        if lib == "0":
            return owner
        if lib == "-1":
            return self.main
        if lib.startswith("@rpath/"):
            for root in self.rpaths.get(owner, ()):
                path = posixpath.normpath(posixpath.join(root, lib[7:]))
                if path in self.paths:
                    return self.paths[path]
            return None
        return self.paths.get(expand(lib, owner, self.main))

    def walk(self, root):
        todo = deque([(root, self.rpaths.get(self.main, ()))])
        while todo:
            owner, inherited = todo.popleft()
            if owner in self.deps:
                continue
            image = self.images[owner]
            roots = [expand(p, owner, self.main) for p in image.get("rpaths", ())]
            self.rpaths[owner] = tuple(dict.fromkeys([*roots, *inherited]))
            self.deps[owner] = []
            for lib, _ in image["loads"]:
                target = self.target(owner, lib)
                if target:
                    self.deps[owner].append(target)
                    todo.append((target, self.rpaths[owner]))

    def closure(self, owner):
        if owner not in self.loaded:
            found = set()
            todo = [self.main, owner]
            while todo:
                current = todo.pop()
                if current not in found:
                    found.add(current)
                    todo.extend(self.deps[current])
            self.loaded[owner] = sorted(found)
        return self.loaded[owner]

    def provider(self, name, sym, seen=None):
        if not name:
            return ""
        if sym in self.symbols[name] or not sym:
            return name
        if seen is None:
            seen = set()
        if (name, sym) in seen:
            return ""
        seen.add((name, sym))
        alias = self.aliases[name].get(sym)
        if alias:
            lib, original = alias
            return self.provider(self.target(name, lib), original, seen)
        for lib in self.images[name]["reexports"]:
            hit = self.provider(self.target(name, lib), sym, seen)
            if hit:
                return hit
        return ""

    def bind(self, need):
        if need.library in ("-2", "-3"):  # flat / weak lookup, not necessarily a weak import
            # Existence only. Duplicate weak definitions do not establish
            # which implementation is ultimately selected by dyld.
            for name in self.closure(need.owner):
                if need.symbol in self.symbols[name] or need.symbol in self.aliases[name]:
                    hit = self.provider(name, need.symbol)
                    if hit:
                        return hit
            return ""
        return self.provider(self.target(need.owner, need.library), need.symbol)

    def answers(self, needs):
        providers = {n: self.bind(n) for n in needs}
        missing = {n.symbol for n, result in providers.items() if not result and n.symbol}
        # Another provider is a relocation hint, never a two-level bind success.
        elsewhere = defaultdict(list)
        for name in self.images:
            if name.startswith(APP):
                continue
            for sym in missing.intersection(self.symbols[name]):
                elsewhere[sym].append(name)
            for sym in missing.intersection(self.aliases[name]):
                if self.provider(name, sym):
                    elsewhere[sym].append(name)
        return {n: Answer(hit, "" if hit else ",".join(sorted(elsewhere.get(n.symbol, ()))))
                for n, hit in providers.items()}


def check(path, main, images, needs, probes=None):
    rows = inventory(path)
    meta = next(rows)
    if not re.fullmatch(r"16\.\d+(?:\.\d+)?", meta["runtime"]) or not meta["build"]:
        raise ValueError(f"Expected iOS 16 runtime metadata: {path}")
    space = Namespace(main, images, rows)
    if len(space.images) == len(images):
        raise ValueError(f"No system images: {path}")
    results = space.answers(needs)
    key = (os16_device.version(meta["runtime"]), meta["build"])
    if probes and key in probes and os16_device.SYSTEM in space.images:
        terminals = os16_device.host_reexports(space.images)
        for n, result in results.items():
            if (n.library != os16_device.SYSTEM or result.provider
                    or not n.symbol or n.symbol not in probes[key]):
                continue
            match = os16_device.probe_match(probes[key][n.symbol], terminals)
            if match:
                actual, method = match
                results[n] = Answer(actual, result.alternatives, method)
    return meta, results


def report(output, baseline, floor, downgraded=()):
    counts = Counter()
    reserved = {row["symbol"] for row in check_exports.inventory()
                if check_exports.scope(row).startswith("null-")}
    writer = csv.writer(output, delimiter="\t", lineterminator="\n")
    writer.writerow(("change", "resolution", "binary", "strength", "library", "symbol",
                     "baseline_provider", "floor_provider", "other_floor_exports",
                     "baseline_probe", "floor_probe"))
    for n, after in floor.items():
        before = baseline[n]
        if not before.provider and n.strength == "S":
            counts["baseline_unanswered" if n.symbol else "baseline_missing_loads"] += 1
        if before.evidence:
            counts["baseline_probed_" + n.strength] += 1
        if after.evidence:
            counts["probed_" + n.strength] += 1
        if after.provider and before.provider == after.provider and not (before.evidence or after.evidence):
            continue
        if after.provider:
            change = "provider_changed" if before.provider else "floor_only"
            if before.provider == after.provider:
                change = "probe_both"
            result = "resolved"
        else:
            change = "lost" if before.provider else "missing_both"
            result = "relocated" if after.alternatives else "absent"
            if n.strength == "S":
                counts["unanswered" if n.symbol else "missing_loads"] += 1
                if before.provider:
                    counts["lost_strong"] += 1
            elif n in downgraded:
                if n.symbol in reserved:
                    result = "reserved_descriptor"
                elif n.symbol in NULL_DEFAULTS:
                    result = "reserved_default"
                else:
                    result = "unexpected_null"
                    counts["unanswered"] += 1
                counts[result] += 1
            elif before.provider:
                counts["lost_weak"] += 1
            elif not n.symbol:
                counts["weak_missing_loads"] += 1
            elif n.library == "@rpath/" + LIBS[0]:
                counts["compat_weak_null"] += 1
            else:
                counts["other_weak_null"] += 1
        writer.writerow((change, result, n.owner[len(APP):], n.strength, n.library, n.symbol,
                         before.provider, after.provider, after.alternatives, before.evidence, after.evidence))
    return counts


def compare(path, executable, images, needs, base_meta, base, work, probes):
    meta, floor = check(path, executable, images, needs, probes)
    path = work / f"floor-{meta['runtime']}.tsv"
    downgraded = {Need(owner, "W", lib, sym) for owner, image in images.items()
                  for lib, sym in image.get("downgraded", ())}
    with path.open("w", encoding="utf8", newline="") as output:
        counts = report(output, base, floor, downgraded)
    print(f"{base_meta['runtime']} ({base_meta['build']}) -> {meta['runtime']} ({meta['build']})")
    print(" ".join(f"{key}={counts[key]}" for key in (
        "unanswered", "missing_loads", "lost_strong", "lost_weak", "unexpected_null",
        "reserved_descriptor", "reserved_default", "compat_weak_null", "other_weak_null",
        "weak_missing_loads", "baseline_unanswered", "baseline_missing_loads",
        "baseline_probed_S", "baseline_probed_W", "probed_S", "probed_W")))
    print(path)
    return bool(counts["unanswered"] or counts["missing_loads"] or
                counts["baseline_unanswered"] or counts["baseline_missing_loads"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app")
    for arg in ("bundle", "compat", "baseline"):
        parser.add_argument("--" + arg, type=Path, required=True)
    parser.add_argument("--floor", type=Path, required=True, nargs="+")
    parser.add_argument("--libsystem", type=Path, nargs="+", default=[],
                        help="libsystem.tsv from each runtime, including the baseline")
    args = parser.parse_args()
    probes = os16_device.probes(args.libsystem)
    config = app_profile.profile(args.app)
    work = ROOT / ".ci/local" / config["APP_ID"]
    work.mkdir(parents=True, exist_ok=True)
    images = inputs(config, args.bundle, args.compat, work)
    for name, image in images.items():
        print(f"{name[len(APP):]} imports={len(image['imports'])} minos={image.get('minos')}")
    needs = requirements(images)
    print(f"{config['APP_ID']} unique_imports={sum(bool(n.symbol) for n in needs)}")
    executable = APP + config["EXE"]
    base_meta, base = check(args.baseline, executable, images, needs, probes)
    failed = False
    for path in args.floor:
        failed |= compare(path, executable, images, needs, base_meta, base, work, probes)
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
