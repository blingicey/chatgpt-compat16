"""Treat incomplete simulator tests and process termination as failures."""
from pathlib import Path
import os
import re
import sys


def verify(folder, env):
    errors, summary = [], []
    def read(name):
        f = folder / name
        return f.read_text(encoding="utf-8", errors="replace") if f.is_file() else ""

    if not re.search(r'(?m)^\s*[1-9]\d*\s+.*com\.openai\.chat(?:\[|\s|$)', read("running.txt")):
        errors.append("app process missing")
    if not (folder / "screen.png").is_file():
        errors.append("missing final screenshot")
    for f in ["crash_summary.txt", "GPTCompat16_missing.log"]:
        if read(f).strip():
            errors.append("nonempty " + f)
    if re.search(r'uncaught |fatal signal=|missing API:', read("GPTCompat16.log")):
        errors.append("fatal diagnostic recorded")
    names = [s for s in env.get("CC_SELFTEST", "").split(",") if s]
    if env.get("CC_SAFETY_TEST") == "1":
        names.append("safety")
    for name in names:
        data = read("safety_test.txt" if name == "safety" else f"selftest_{name}.txt")
        checks = re.findall(r"(?m)(?:^|\] )(PASS|FAIL) ", data)
        done = re.findall(rf"(?m)\bDONE {re.escape(name)} pass=(\d+) fail=(\d+)\s*$", data)
        if (len(done) != 1 or int(done[0][1]) != 0 or int(done[0][0]) < 1
                or int(done[0][0]) != checks.count("PASS") or "FAIL" in checks):
            errors.append(f"{name}  {checks.count('PASS')} passed, {checks.count('FAIL')} failed, completion {done}")
        else:
            summary.append(f"{name}  {len(checks)} passed")
    modes = env.get("CC_OBSTEST", "")
    obs = read("obstest.txt")
    for key, marker in {"1": "mode=1 done PASS", "0": "mode=0 done control", "s": "PASS stream"}.items():
        if key not in modes:
            continue
        if marker not in obs:
            errors.append("missing " + marker)
        else:
            summary.append(marker)
    if env.get("CC_CRAWL") == "1":
        log = read("crawl.log")
        if "\tscreen\t" not in log or "\tdone\t" not in log or "\taction\t" not in log:
            errors.append("incomplete traversal")
    if env.get("CC_ROUTE") == "1" and env.get("CC_ROUTE_SCRIPT"):
        script = read("route.txt")
        failures = re.findall(r"(?m)\[(?:wait|script|tap|shot)\] [^\n]*(?:TIMEOUT|unknown step|exception in|not found|activated=0|no window)", script)
        if "[script] done" not in script or failures:
            errors.append(f"route script incomplete or {len(failures)} unsuccessful steps")
        else:
            summary.append("route script completed")
    if env.get("CC_OBJC_INV") == "1":
        report, smoke = read("objc_gap.txt"), read("objc_smoke.txt")
        if "STRONG-MISSING=0" not in report or "PASS " not in smoke or re.search(r"FAIL |EXCEPTION", smoke):
            errors.append("runtime class or smoke check incomplete")
        verify_log = read("objc_verify.txt")
        if not re.search(r"unreviewed gaps=0\b", verify_log) or not re.search(r"inventory or ABI errors=0\b", verify_log):
            errors.append("unreviewed Objective-C selector or ABI inventory failure")
        if env.get("CC_OBJC_PROTOCOLS") == "1" and not read("objc_unmatched.txt"):
            errors.append("missing Objective-C protocol classification")
    if env.get("CC_GLYPH") == "1":
        if "system-render-equal=1 samples=24" not in read("glyph.txt") or not (folder/"glyphs.png").is_file():
            errors.append("missing glyph comparison or system rendering changed")
        if "nonempty=48/48 logo-centered=2/2" not in read("glyph.txt"):
            errors.append("empty custom symbol or cropped logo in UIKit contact sheet")
    return summary, errors


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    summary, errors = verify(folder, {k[13:]: v for k, v in os.environ.items() if k.startswith("SIMCTL_CHILD_")})
    report = "\n".join(["OK " + s for s in summary] + ["FAIL " + s for s in errors])
    report += f"\n{len(errors)} failed checks. Review screenshots and per-test output separately.\n"
    (folder/"checks.txt").write_text(report, encoding="utf-8")
    print(report)
    sys.exit(bool(errors))
