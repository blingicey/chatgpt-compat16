"""Check the Claude profile offline, optionally against a merged build artifact.

python gpt/verify_claude.py
python gpt/verify_claude.py --device build/iphoneos
python gpt/verify_claude.py --main .ci/local/MAIN.patched
No app, SDK, network or external packages required.
"""
import argparse
import csv
import re
import struct
import sys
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
        redirect = DATA / f"redirect_{image}.tsv"
        ours = {r[-1] for r in lines(redirect)} if redirect.is_file() else set()
        check({s for s in targets if s.startswith("_cc16_")} == ours, f"Stale redirections for {image}")
        check(set(targets) - ours <= {r[-1] for r in gen}, f"Stale report for {image}")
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


def audited_stubs(rows):
    """Original device build 51934464569, including the six async records."""
    audit = set()
    for key, count in [("media", 56), ("services", 34)]:
        path = ROOT / "gpt" / f"claude_p2_{key}.tsv"
        with path.open(encoding="utf8", newline="") as source:
            items = list(csv.DictReader(source, delimiter="\t"))
        check(len(items) == count, f"Incomplete P2 table {key}")
        for r in items:
            check(all(r[field].strip() for field in ("symbol", "feature", "guard", "evidence", "action"))
                  and "0x" in r["evidence"], f"Incomplete audit: {r}")
            check(r["symbol"] not in audit, f"Duplicate P2 target: {r}")
            audit.add(r["symbol"])
    kinds = Counter(r["report"] for r in rows if r["symbol"] in audit and r["binary"] == "MAIN"
                    and r["priority"] == "P2" and r["bind"] == "S")
    check(kinds == {"F": 84, "A": 6}, f"Changed P2 coverage: {kinds}")
    return audit


def check_pack(path):
    """Verify the pinned descriptor, conformance and type-name offsets in the patched main image."""
    data = path.read_bytes()
    sys.path.insert(0, str(ROOT / 'tools'))
    from claude_intents import ORIGINAL, HIDDEN
    for at, expected in {**ORIGINAL, **HIDDEN}.items():
        check(struct.unpack_from("<I", data, at)[0] == expected, "Intent card visibility")

    def relative(at):
        return at + struct.unpack_from("<i", data, at)[0]

    def local_pointer(at):
        return struct.unpack_from("<Q", data, at)[0] & 0xffffffff

    d = 0x425eed8
    check(struct.unpack_from("<4HB", data, d+36) == (1, 3, 5, 0, 0), "Wrong pack header")
    check(relative(d+12) == 0x31a7c0 and relative(0x39b4764) == d, "Wrong pack accessor or Mc")
    for at, count, req in [(0x425ef50, 5, 3), (0x4233dfc, 2, 0)]:
        check(struct.unpack_from("<4HB", data, at+36) == (1, req, count, 0, 0), hex(at))
    for at, n in [(0x3f3ce28, 1), (0x3f83510, 4)]:
        check(relative(at+4) == 0x4233dfc and struct.unpack_from("<II", data, at+12) == (0x30100, 0x80)
              and struct.unpack_from("<I", data, at+28)[0] == n
              and struct.unpack_from("<I", data, at+32+8*n)[0] == 0x30000, hex(at))
    check([local_pointer(0x4c98650+i*8) for i in range(5)] ==
          [0x3e90e23, 0x3e4e2d9, 0x3e9f8a7, 0x3ea293b, 0x3e51e7d], "ChatFeature slots")
    check(relative(0x42e8548) == 0x3e4e2d8 and relative(0x42e85b8) == 0x3e51e7c and
          local_pointer(0x4c567d0) == 0x3e40241, "Opaque and forwarding requirements")
    for orig, clone, count in ((0x425eed8, 0x7300, 3), (0x425ef50, 0x7380, 3), (0x4233dfc, 0x7400, 0),
                               (0x4233dfc, 0x7480, 0), (0x4233dfc, 0x7580, 0)):
        refs = [8, 12, 16, 32] + [48+i*12+j for i in range(count) for j in (4, 8)]
        check(relative(clone+4) == (0x7300 if count and clone == 0x7380 else relative(orig+4))
              and all(relative(orig+j) == relative(clone+j) for j in refs)
              and data[orig+36:orig+48] == data[clone+36:clone+48], "Empty metadata cache")
    check([relative(i) for i in (0x7500, 0x7504, 0x7508, 0x7520)] ==
          [0x42ffdd8, 0x7300, 0x4c98620, 0x7500] and
          data[0x750c:0x751c] == data[0x39b476c:0x39b477c], "Empty ChatFeature conformance")
    check(relative(0x700c) == 0x7040 and relative(0x720c) == 0x18574 and
          all(data[at] == 1 and relative(at+1) == 0x7000 and data[at+5:at+10] == b"ySimG"
              for at in (0x3e591d7, 0x3eb56ec)), "Empty or query pack accessor")
    slots = [0x4a3c1f0, 0x4a394d8, 0x4a3b628, 0x4a373c0, 0x4a3a410, 0x4a3c5a8, 0x4a38260, 0x4a39748]
    types = [0x425a200, d, 0x4245340, 0x43261fc, 0x41f3cd0, 0x41f3fc4, 0x423e950, 0x423ea7c]
    check(list(map(local_pointer, slots)) == types, "Feature types changed")
    conformances = [0x39ede5c, 0x39e9860, 0x39f0f68, 0x39f454c, 0x39e9268, 0x39f1370]
    for ty, mc in zip(types[2:], conformances):
        check(relative(mc+4) == ty and local_pointer(relative(mc)-1) == 0x42ffdd8, hex(mc))
    check([relative(t + 12) for t in types] ==
          [0x31a784, 0x31a7c0, 0x31cb24, 0x3132e34, 0x31a39c, 0x31a46c, 0x31cb44, 0x31cb64],
          "Unexpected metadata accessor")
    check(local_pointer(0x487b4f0) == 0x4157ad8 and relative(0x39b4768) == 0x4c98620,
          "Unexpected modifier witness or ChatFeatures conformance template")
    check(struct.unpack_from("<I", data, 0x425df80)[0] == 2 and
          relative(0x425df8c) == 0x362ea8 and relative(0x425df98) == 0x2a78118 and
          relative(0x425df9c) == 0x4cc0f50 and struct.unpack_from("<I", data, 0x16bbb68)[0] == 0xaa0103e0,
          "Unexpected JSONDecoder overrides or super call")
    template = 0x4d21398
    check(local_pointer(template) == 0x39f0bd8 and relative(0x39f0be0) == template,
          "Unexpected AppWiring witness table template")
    check(local_pointer(template+24) == 0x3ed1f53 and local_pointer(template+32) == 0x3ed24f9,
          "Unexpected Root or feature associated type")
    positions = [0, 6, 12, 18, 23, 28, 33, 38]
    hits = []
    for at in range(0x3ed1f52, 0x3ed40d2+1):
        if data[at+43:at+47] != b"QPGG":
            continue
        check(data[at+5] == data[at+11] == ord("y") and data[at+17] == ord("_"), hex(at))
        check(all(data[at+i] == 2 and relative(at+i+1) == slot
                  for i, slot in zip(positions, slots)), hex(at))
        hits.append(at)
    check(len(hits) == 28 and hits[0] == 0x3ed1f52+35, "Unexpected concrete pack references")
    print("Verified 28 concrete pack references, six type/conformance pairs, patched header and JSONDecoder overrides")


def symbols(path):
    """Read external definitions from a thin arm64 build artifact, not the app."""
    data = path.read_bytes()
    check(struct.unpack_from("<II", data) == (0xfeedfacf, 0x100000c), path)
    pos = 32
    sections, table = {}, {}
    for _ in range(struct.unpack_from("<I", data, 16)[0]):
        cmd, length = struct.unpack_from("<II", data, pos)
        if cmd == 0x19:  # LC_SEGMENT_64
            for i in range(struct.unpack_from("<I", data, pos + 64)[0]):
                name, _, addr, size, offset = struct.unpack_from("<16s16sQQI", data, pos + 72 + i*80)
                sections[len(sections) + 1] = name.rstrip(b"\0"), addr, size, offset
        if cmd == 2:  # LC_SYMTAB
            start, count, strings, length_strings = struct.unpack_from("<IIII", data, pos + 8)
            for i in range(start, start + count*16, 16):
                index, flags, section, _, value = struct.unpack_from("<IBBHQ", data, i)
                if flags & 0xef not in (0x0f, 0x03):  # N_SECT or N_ABS | N_EXT
                    continue
                end = data.index(b"\0", strings + index, strings + length_strings)
                table[data[strings + index:end].decode("utf8")] = (section, value)
        pos += length
    check(table and sections, f"No exported symbol table in {path}")
    return table, sections, data


def check_link(folder, targets, exports, stubs):
    """Prove the ld aliases and async entry points from a single relay build."""
    log = (folder.parent / "compile.txt").read_text(encoding="utf8", errors="replace")
    aliases = dict((target, source) for source, target in
                   re.findall(r"^\s*(?:G_)?alias (\S+) -> (\S+)", log, re.M))
    witnesses = dict(re.findall(r"^\s*wp (\S+) <- (\S+)", log, re.M))
    direct = symbols(folder / "pass0.dylib")[0]
    final, sections, data = symbols(folder / "libGPTCompat16.dylib")
    # App code switches using imported resilient enum tags. Keep the three
    # original aliases and check all six payloads before shipping a bridge.
    tags = ("passkeyAssertion", "passkeyRegistration", "securityKeyAssertion",
            "securityKeyRegistration", "appleID", "password")
    for index, case in enumerate(tags):
        suffix = str(len(case)) + case + "y"
        local, = (s for s in final if "CCASAuthorizationResultO" + suffix in s and s.endswith("FWC"))
        section, addr = final[local]
        _, vm, _, file_pos = sections[section]
        check(struct.unpack_from("<I", data, file_pos + addr - vm)[0] == index,
              f"Invalid native authorization tag {case}")
        if index < 3:
            system, = (s for s in targets if "UI21ASAuthorizationResultO" + suffix in s and s.endswith("FWC"))
            check(final.get(system) == final[local], f"Misbound authorization tag {case}")
    check("_OBJC_CLASS_$_CCWebHTTPS" in final and b"CCWebSheet16" in data and
          "_cc_web_session_create" in final and b"fixture.invalid" not in data and b"CCClaudeOffline" not in data and
          not any(s.startswith(("_cc_web_test_", "_cc_check_authorization_", "_cc_authorization_ready",
                                "_cc_preview_force", "_cc_selftest_claudepreview", "_cc_probe_chat_",
                                "_cc_probe_query_rows", "_cc_probe_query_cursor", "_cc_query_owned_string",
                                "_cc_query_fixture", "_cc_pack_equal",
                                "_cc_pack_some", "_cc_pack_none", "_cc_local_review", "_cc_web_app_probe",
                                "_cc_selftest_claudegap", "_cc_selftest_claudesummary", "_cc_selftest_claudeocr", "_cc_gap_", "_cc_la_test_",
                                "_cc_names_original", "_cc_names_nameable", "_cc16_url_part"))
                  for s in final), "Incomplete web bridge or simulator code in device library")
    check("_cc_la_unknown_policy_exception" in final, "LocalAuthentication policy guard missing")
    atomic = "_$s15Synchronization6AtomicVMn"
    storage = "_$s11GPTCompat1615CCAtomicStorageVMn"
    check(aliases.get(atomic) == storage and final[atomic] == final[storage], "Unconstrained Atomic descriptor")
    _, address = final[atomic]
    _, vm, _, off = sections[final[atomic][0]]
    check(struct.unpack_from("<4H", data, off + address - vm + 36) == (1, 1, 2, 0),
          "Atomic needs both value metadata and an AtomicRepresentable witness")
    picker, = (s for s in targets if "PKToolPickerInkingItem" in s and s.endswith("tcfC"))
    init, = (s for s in final if "CCPickerInkingItem" in s and s.endswith("tcfc"))
    check(picker in direct and picker not in aliases and final[picker] != final[init],
          "Allocating picker initializer must not call tcfc on an unallocated instance")
    sys.path.insert(0, str(ROOT / "tools"))
    from claude_empty import PLOT_NAMES
    for old, new in PLOT_NAMES.values():
        check(old in final and new in direct and new in final and new not in stubs,
              f"Missing Claude chart export {new}")
    # These F entries are data. A pointer-sized Objective-C object reference
    # can link successfully while violating the scalar ABI at the call site.
    words = {"_UIAccessibilityTraitToggleButton": 1,
             "_NSDeviceCertificationiPhonePerformanceGaming": -1}
    for name, value in words.items():
        section, address = final[name]
        kind, base, size, offset = sections[section]
        check(kind == b"__const" and base <= address <= base + size - 8 and
              struct.unpack_from("<q", data, offset + address - base)[0] == value,
              f"Unexpected scalar constant {name}")
    counts = Counter()
    for name, kind in targets.items():
        check((name in exports) == (name in final), f"nm/dylib disagree for {name}")
        if name not in final:
            check(kind == "D", f"Missing {name}")
            counts["NULL"] += 1
            continue
        section, addr = final[name]
        if name == "__swiftImmortalRefCount":
            check(kind == "D" and name not in stubs and direct.get(name) == final[name]
                  and (section, addr) == (0, 0x80000004ffffffff), "Wrong Swift ARC absolute")
            counts["absolute"] += 1
            continue
        segment, base, length, offset = sections[section]
        if name in stubs:
            check(kind in ("F", "A"), f"Data stub {name}")
            counts["trap"] += 1
            continue
        if name in aliases:
            source = aliases[name]
            check(source in direct and final.get(source) == final[name], f"Bad alias {source} -> {name}")
            counts["alias"] += 1
        elif name in witnesses:
            check(witnesses[name] in final and segment == b"__data", f"Bad WP source for {name}")
            counts["WP"] += 1
        else:
            check(name in direct, f"No implementation or alias recorded for {name}")
            counts["direct"] += 1
        if kind == "A":
            check(base <= addr and addr + 8 <= base + length, name)
            rel, size = struct.unpack_from("<iI", data, offset + addr - base)
            check(name.endswith("Tu") and name[:-2] in final and
                  final[name[:-2]][1] == addr + rel and size > 0, f"Bad async record {name}")
    print("Linked Claude targets", dict(counts))


def check_device(folder, rows, targets):
    exports = set((folder / "exported.txt").read_text(encoding="utf8").splitlines())
    stubs = set(re.findall(r'^\s*\.globl\s+"([^"]+)"',
                           (folder / "stubs.s").read_text(encoding="utf8"), re.M))
    required = {s for s, k in targets.items() if k in ("F", "A")}
    real = {r["symbol"] for r in rows if r["priority"] in ("P0", "P1")
            or r["decision"] == "ALIAS" or r["preview"] in ("s13", "direct")}
    real.update(audited_stubs(rows))
    real.update(r["symbol"] for r in rows if r["bind"] == "S" and r["report"] == "D"
                and r["decision"] != "NULL")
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
    check(not (folder / "missing_exports.txt").read_text().strip(), "Nonempty union missing_exports.txt")
    nulls = set((folder / "missing_data.txt").read_text(encoding="utf8").splitlines())
    check(nulls & targets.keys() == {s for s, k in targets.items() if k == "D" and s not in exports},
          "Inconsistent missing data inventory")
    for key in ("MAIN", "GMAPS", "BRIDGE", "LINK"):
        names = {r["symbol"] for r in rows if r["binary"] == key and r["report"] in ("F", "A")}
        print(f"{key} F/A={len(names)} missing={len(names - exports)} traps={len(names & stubs)}")
    check_link(folder, targets, exports, stubs)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", type=Path, help="complete build artifact's iphoneos directory")
    parser.add_argument("--main", type=Path, help="patched, thin MAIN image under .ci/local")
    args = parser.parse_args()
    records, union = profile()
    if args.main:
        check_pack(args.main)
    if args.device:
        check_device(args.device, records, union)
