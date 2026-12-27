"""Join one device export into a single incident summary.

usage: incident.py <export dir or files...> [--compat DIR] [--patched DIR]

Reads GPTCompat16.log, GPTCompat16.prev.log and the system's .ips crash
reports for the same app. Splits the logs into launches at each
"launch build=" line, pairs every crash report with the launch that started
at the report's process-launch time and app version, and prints for each
incident: launch identity, first failed site in our log, crash reason
(including loader reason and missing symbol), faulting and last-exception
frames attributed to MAIN/CGF/compat images, image UUIDs, and the explicit
uncertainty when nothing pairs. --compat / --patched give the device build's
files so that UUIDs can be compared and libGPTCompat16 frames named.

Only fixed fields are printed: image base names, offsets, symbol names,
exception codes and our own log lines (which never contain typed text or
tokens). Paths, container identifiers and register values are dropped.
Idea for a launch/phase join and first failed site after px86-dev/Encore-Lite
scripts/crash.py and launch_log.sh at af53e2a (GPL-3.0); written anew here.
"""
import argparse
import csv
from functools import lru_cache
import datetime as dt
import json
from pathlib import Path
import re
import struct
import sys

FAIL = re.compile(r"\b(fatal API|missing API|missing selector|uncaught|fatal signal|fatal frames|fatal compat|fatal type)\b")
LAUNCH = re.compile(r"^(\d\d):(\d\d):(\d\d)\.(\d{3}) \+[\d.]+ \S+ launch build=(\S+)(.*)$")
FIELD = re.compile(r"\b(app|os|lib|obs)=(\S+)")
APP_IMAGES = {"ChatGPT.framework": "CGF", "OpenAIXPlat.framework": "XPLAT",
              "ExperianIDVerifySDK.framework": "EXP",
              "ChatGPTFinanceExperianImplementation.framework": "FIN"}
COMPAT = ("libGPTCompat16.dylib", "libswiftObservation.dylib", "libswiftSynchronization.dylib")
IDENTITY = re.compile(r" incident start_ms=(\d{12,15}) MAIN=([A-Fa-f0-9-]+) CGF=([A-Fa-f0-9-]+) compat=([A-Fa-f0-9-]+)$")
EVENT = re.compile(r"^(?:\d\d:\d\d:\d\d\.\d{3} )?(\+[\d.]+) (?:M|T\d+) "
                   r"(library ref|type miss)=([A-Za-z.]+) site=((?:MAIN|CGF)\+0x[0-9a-f]+) "
                   r"kind=(\d+) rewrite=([01])$")
HANG = {0x8BADF00D: "watchdog (main thread did not respond)", 0xC00010FF: "thermal",
        0xDEAD10CC: "held a file lock or database in the background"}


def seconds(h, m, s, ms):
    return int(h) * 3600 + int(m) * 60 + int(s) + int(ms) / 1000


def read_logs(paths):
    """Launch records in time order of their files: prev log first."""
    launches = []
    current = None
    for path in sorted(paths, key=lambda p: (".prev." not in p.name, p.name)):
        lines = path.read_text(encoding="utf8", errors="replace").splitlines()
        if not lines or not lines[0].startswith("---- rotated:"):
            current = None
        for raw in lines:
            m = LAUNCH.match(raw)
            if m:
                fields = dict(FIELD.findall(m.group(6)))
                current = dict(file=path.name, start=seconds(*m.group(1, 2, 3, 4)), clock=raw[:12],
                               build=m.group(5), fields=fields, fails=[], events=[], identities={}, epoch=None)
                launches.append(current)
                continue
            if current is None:
                continue
            if m := IDENTITY.search(raw):
                current["epoch"] = int(m[1]) / 1000
                current["identities"] = {key: val.upper() for key, val in
                                         zip(("MAIN", "CGF", COMPAT[0]), m.groups()[1:]) if len(val) == 36}
            if m := EVENT.fullmatch(raw):
                if len(current["events"]) < 32:
                    current["events"].append(f"{m[1]} {m[2]}={m[3]} site={m[4]} kind={m[5]} rewrite={m[6]}")
            if FAIL.search(raw) and len(current["fails"]) < 8:
                current["fails"].append(raw)
    return launches


def read_ips(path):
    text = path.read_text(encoding="utf8", errors="replace")
    head, _, body = text.partition("\n")
    try:
        header, data = json.loads(head), json.loads(body)
    except ValueError:
        return None
    if not isinstance(header, dict) or not isinstance(data, dict):
        return None
    bundle = (data.get("bundleInfo") or {}).get("CFBundleIdentifier") or header.get("bundleID")
    if bundle and bundle != "com.openai.chat":
        return None
    if not bundle and (data.get("procName") or header.get("app_name") or header.get("name")) != "ChatGPT":
        return None
    return dict(file=path.name, header=header, data=data)


def clock(stamp):
    """Local time of day from an .ips time string, e.g. '2026-12-26 20:07:17.1470 +0900'."""
    m = re.search(r"(\d\d):(\d\d):(\d\d)(?:\.(\d+))?", stamp or "")
    if not m:
        return None
    frac = (m.group(4) or "0")[:3].ljust(3, "0")
    return seconds(m.group(1), m.group(2), m.group(3), frac)


def image_label(image):
    name = (image.get("path") or image.get("name") or "?").rstrip("/")
    base = name.split("/")[-1]
    for folder, key in APP_IMAGES.items():
        if "/" + folder + "/" in name or (base == folder.split(".")[0] and "/Frameworks/" in name):
            return key
    if base in COMPAT:
        return base
    if name.endswith(".app/" + base):
        return "MAIN"
    return base


@lru_cache(maxsize=2)
def library_sites(version):
    """Only exact recorded call sites or their arm64 return addresses."""
    path = Path(__file__).resolve().parents[1] / "docs" / "library_targets.tsv"
    sites = {}
    if version not in ("1.2026.328", "1.2026.342") or not path.is_file():
        return sites
    suffix = version[-3:]
    with path.open(encoding="utf8") as f:
        for row in csv.DictReader(f, delimiter="\t"):
            site = row["site_" + suffix]
            if not site.startswith("0x") or row["kind"] != "F":
                continue
            sites[row["image"], int(site, 16)] = row["API"]
    return sites


def library_note(sites, label, offset):
    for delta in (0, 4):
        if (label, offset - delta) in sites:
            return f" [Library candidate site {label}+{offset-delta:#x} {sites[label, offset-delta]}]"
    return ""


def frames(data, frame_list, limit=32):
    images = data.get("usedImages", [])
    out = []
    for fr in frame_list[:limit]:
        idx = fr.get("imageIndex")
        image = images[idx] if isinstance(idx, int) and 0 <= idx < len(images) else {}
        sym = fr.get("symbol")
        loc = f"{sym}+{fr.get('symbolLocation', 0)}" if sym else ""
        out.append((image_label(image), fr.get("imageOffset", 0), loc))
    return out


def reason(data):
    exc, term = data.get("exception") or {}, data.get("termination") or {}
    parts = []
    if exc:
        parts.append(f"exception {exc.get('type', '?')} {exc.get('signal', '')} {exc.get('subtype', '')}".strip())
    if term:
        code = term.get("code")
        parts.append(f"termination {term.get('namespace', '?')} code={code:#x}" if isinstance(code, int)
                     else f"termination {term.get('namespace', '?')} code={code}")
        if term.get("namespace") == "FRONTBOARD" and isinstance(code, int) and code in HANG:
            parts.append("hang: " + HANG[code])
        # Termination reasons and details can contain arbitrary arguments
        # and paths. Only extract the missing loader symbol, never its tail.
        if term.get("namespace") == "DYLD":
            reasons = term.get("reasons", [])
            for val in (reasons if isinstance(reasons, list) else [reasons])[:4]:
                match = re.search(r"(?m)^Symbol not found: ([_$A-Za-z0-9.]+)\s*$", str(val))
                if match:
                    parts.append("Symbol not found: " + match[1])
    return parts


def uuids(data, keys):
    seen = {}
    for image in data.get("usedImages", []):
        label = image_label(image)
        if label in keys and image.get("uuid"):
            seen.setdefault(label, image["uuid"].upper())
    return seen


def macho_uuid(path):
    try:
        b = path.read_bytes()
    except OSError:
        return None
    if b[:4] != b"\xcf\xfa\xed\xfe":
        return None
    ncmds = struct.unpack_from("<I", b, 16)[0]
    p = 32
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", b, p)
        if cmd == 0x1B:
            u = b[p + 8:p + 24].hex().upper()
            return f"{u[:8]}-{u[8:12]}-{u[12:16]}-{u[16:20]}-{u[20:]}"
        p += size
    return None


def symbols(path):
    """Sorted (offset, name) of defined symbols in a thin arm64 dylib, from LC_SYMTAB."""
    b = path.read_bytes()
    ncmds = struct.unpack_from("<I", b, 16)[0]
    p, text, table = 32, 0, None
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", b, p)
        if cmd == 0x19 and b[p + 8:p + 24].rstrip(b"\0") == b"__TEXT":
            text = struct.unpack_from("<Q", b, p + 24)[0]
        if cmd == 2:
            table = struct.unpack_from("<4I", b, p + 8)
        p += size
    out = []
    if table:
        sym, count, strs, length = table
        for i in range(count):
            strx, typ, sect, _, value = struct.unpack_from("<IBBHQ", b, sym + i * 16)
            if typ & 0xE0 or not sect or typ & 0x0E != 0x0E:
                continue
            end = b.index(b"\0", strs + strx)
            out.append((value - text, b[strs + strx:end].decode("utf8", "replace")))
    return sorted(out)


def name_at(table, offset):
    lo, hi = 0, len(table)
    while lo < hi:
        mid = (lo + hi) // 2
        if table[mid][0] <= offset:
            lo = mid + 1
        else:
            hi = mid
    return f"{table[lo - 1][1]}+{offset - table[lo - 1][0]:#x}" if lo else ""


def pair(report, launches):
    hdr, data = report["header"], report["data"]
    when = clock(data.get("procLaunch")) if data.get("procLaunch") else None
    version = hdr.get("app_version") or (data.get("bundleInfo") or {}).get("CFBundleShortVersionString")
    term = data.get("termination") or {}
    if term.get("namespace") == "DYLD" and term.get("code") == 4:
        return None
    try:
        stamp = dt.datetime.fromisoformat(re.sub(r" ([+-]\d{4})$", r"\1", data.get("procLaunch") or ""))
        epoch = stamp.timestamp() if stamp.tzinfo else None
    except ValueError:
        epoch = None
    candidates = []
    for item in launches:
        if version and item["fields"].get("app") not in (None, version):
            continue
        if when is None:
            continue
        ids = item["identities"]
        if any(ids[k] != v for k, v in uuids(data, ids).items()):
            continue
        exact = epoch is not None and item["epoch"] is not None
        if exact:
            gap = abs(epoch - item["epoch"])
        else:
            gap = abs(item["start"] - when)
            gap = min(gap, 86400 - gap)
        if gap <= 10:
            candidates.append((not exact, gap, item))
    candidates.sort(key=lambda c: c[:2])
    if not candidates or (len(candidates) > 1 and candidates[0][:2] == candidates[1][:2]):
        return None
    return candidates[0][1:]


def evidence(item, write):
    if item["epoch"] is not None:
        write(f"  process start (UTC ms): {round(item['epoch'] * 1000)} "
              + " ".join(f"{k}={v}" for k, v in item["identities"].items()))
    if item["events"]:
        write("  type lookups (may be speculative, not proof of a visible screen or a crash cause):")
        for event in item["events"]:
            write("    " + event)


def summarize(paths, compat=None, patched=None, out=sys.stdout):
    logs = [p for p in paths if re.fullmatch(r"GPTCompat16(\.prev)?\.log", p.name)]
    reports = [r for r in (read_ips(p) for p in paths if p.suffix == ".ips") if r]
    launches = read_logs(logs)
    table = symbols(compat / COMPAT[0]) if compat and (compat / COMPAT[0]).is_file() else None
    expected = {}
    if compat:
        expected.update({n: macho_uuid(compat / n) for n in COMPAT})
    if patched:
        for key in ("MAIN", "CGF", "XPLAT", "EXP", "FIN"):
            expected[key] = macho_uuid(patched / f"{key}.patched")
    w = lambda s="": print(s, file=out)
    w(f"logs: {', '.join(p.name for p in logs) or 'none'}; launches: {len(launches)}; crash reports: {len(reports)}")
    used = set()
    for report in sorted(reports, key=lambda r: r["data"].get("captureTime", "")):
        hdr, data = report["header"], report["data"]
        w()
        w(f"== incident {report['file']}")
        w(f"app {hdr.get('app_name', '?')} {hdr.get('app_version', '?')} ({hdr.get('build_version', '?')}) "
          f"os {hdr.get('os_version', '?')} launched {data.get('procLaunch', '?')} captured {data.get('captureTime', '?')}")
        for line in reason(data):
            w("  " + line)
        match = pair(report, launches)
        loader = (data.get("termination") or {}).get("namespace") == "DYLD"
        if match:
            used.add(id(match[1]))
            item = match[1]
            w(f"log launch {item['clock']} in {item['file']} (gap {match[0]:.1f} s): build={item['build']} "
              + " ".join(f"{k}={v}" for k, v in item["fields"].items()))
            evidence(item, w)
            w("  first failed site: " + (item["fails"][0] if item["fails"] else "none logged"))
            for extra in item["fails"][1:4]:
                w("  then: " + extra)
        elif loader:
            w("log launch: none. The loader stopped the process before libGPTCompat16 could write; "
              "the termination reason above is the whole record.")
        else:
            w("log launch: none paired by launch time and version. Uncertain: the log may have rotated, "
              "belong to another build, or the app never reached the compatibility constructor.")
        report_ids = uuids(data, expected)
        can_name = table and expected.get(COMPAT[0]) and report_ids.get(COMPAT[0]) == expected[COMPAT[0]]
        sites = library_sites(hdr.get("app_version") or (data.get("bundleInfo") or {}).get("CFBundleShortVersionString"))
        threads = data.get("threads") or []
        thread = next((t for t in threads if t.get("triggered")), None)
        index = data.get("faultingThread")
        if thread is None and isinstance(index, int) and 0 <= index < len(threads):
            thread = threads[index]
        if thread:
            w("  faulting thread frames:")
            for label, off, loc in frames(data, thread.get("frames", [])):
                if can_name and label == COMPAT[0] and not loc:
                    loc = name_at(table, off)
                w(f"    {label:28s} +{off:#x} {loc}" + library_note(sites, label, off))
        last = data.get("lastExceptionBacktrace")
        if last:
            w("  last exception backtrace:")
            for label, off, loc in frames(data, last):
                w(f"    {label:28s} +{off:#x} {loc}" + library_note(sites, label, off))
        found = uuids(data, {"MAIN", "CGF", "XPLAT", "EXP", "FIN", *COMPAT})
        if found:
            w("  image UUIDs: " + ", ".join(f"{k}={v}" + ("" if k not in expected or expected[k] is None else
                                                          (" (matches build)" if expected[k] == v else
                                                           f" (build has {expected[k]})"))
                                             for k, v in sorted(found.items())))
    for item in launches:
        if id(item) in used:
            continue
        if item["events"] and not item["fails"]:
            w(f"== unpaired type observations {item['clock']} in {item['file']} build={item['build']}")
            evidence(item, w)
        if item["fails"]:
            w()
            w(f"== log-only incident {item['clock']} in {item['file']} build={item['build']} "
              + " ".join(f"{k}={v}" for k, v in item["fields"].items()))
            evidence(item, w)
            w("  first failed site: " + item["fails"][0])
            for extra in item["fails"][1:4]:
                w("  then: " + extra)
            w("  no crash report paired: export the .ips with the same time, or the process was not ended by it.")
    if not reports and not any(i["fails"] for i in launches):
        w("no crash report and no failure line: a hang, a kill or a normal exit leaves no record here.")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("inputs", nargs="+", type=Path)
    ap.add_argument("--compat", type=Path)
    ap.add_argument("--patched", type=Path)
    a = ap.parse_args(argv)
    files = []
    for p in a.inputs:
        files.extend(sorted(x for x in p.rglob("*") if x.is_file()) if p.is_dir() else [p])
    summarize(files, a.compat, a.patched)


if __name__ == "__main__":
    main()
