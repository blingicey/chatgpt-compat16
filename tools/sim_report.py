"""Treat incomplete simulator tests and process termination as failures."""
from pathlib import Path
import os
import re
import sys

if __package__:
    from .app_profile import profile
else:
    from app_profile import profile


def verify(folder, env, *, fixture=False):
    errors, summary = [], []
    def read(name):
        f = folder / name
        return f.read_text(encoding="utf-8", errors="replace") if f.is_file() else ""

    bundle = "org.compat16.fixture" if fixture else env.get("CC_RESIGNED_ID") or profile()["BUNDLE_ID"]
    if fixture and "observation=1" not in read("test_host.txt"):
        errors.append("fixture did not reach the scene")
    if not re.search(rf'(?m)^\s*[1-9]\d*\s+.*{re.escape(bundle)}(?:\[|\s|$)', read("running.txt")):
        errors.append("app process missing")
    if not (folder / "screen.png").is_file():
        errors.append("missing final screenshot")
    for f in ["crash_summary.txt", "GPTCompat16_missing.log"]:
        if read(f).strip():
            errors.append("nonempty " + f)
    diagnostics = read("GPTCompat16.prev.log") + "\n" + read("GPTCompat16.log")
    if re.search(r'uncaught |fatal signal=|missing API:', diagnostics):
        errors.append("fatal diagnostic recorded")
    for line in diagnostics.splitlines():
        if "missing selector " not in line:
            continue
        if (env.get("CC_SAFETY_TEST") == "1" and
                re.search(r"missing selector [+-]\[[^\]]+ cc_missing(?:SafetyScalar|Double|Rect)\]", line)):
            continue
        errors.append("unreviewed missing selector in diagnostic log")
        break
    names = [s for s in env.get("CC_SELFTEST", "").split(",") if s]
    if env.get("CC_SAFETY_TEST") == "1":
        names.append("safety")
    for name in sorted(set(names)) if fixture else names:
        if not re.fullmatch(r"[A-Za-z0-9_]+", name):
            errors.append("invalid test name")
            continue
        data = read("safety_test.txt" if name == "safety" else f"selftest_{name}.txt")
        checks = re.findall(r"(?m)(?:^|\] )(PASS|FAIL) ", data)
        done = re.findall(rf"(?m)\bDONE {re.escape(name)} pass=(\d+) fail=(\d+)\s*$", data)
        if (len(done) != 1 or len(re.findall(r"(?m)(?:^|\] )DONE ", data)) != 1
                or int(done[0][1]) != 0 or int(done[0][0]) < 1
                or int(done[0][0]) != checks.count("PASS") or "FAIL" in checks):
            errors.append(f"{name}  {checks.count('PASS')} passed, {checks.count('FAIL')} failed, completion {done}")
        else:
            summary.append(f"DONE {name} pass={len(checks)} fail=0" if fixture
                           else f"{name}  {len(checks)} passed")
    modes = env.get("CC_OBSTEST", "")
    obs = read("obstest.txt")
    for key, marker in {"1": "mode=1 done PASS", "0": "mode=0 done control", "s": "PASS stream"}.items():
        if key not in modes:
            continue
        label = "stream" if key == "s" else f"mode={key} done"
        failed = "FAIL stream" if key == "s" else label + " FAIL"
        if any(line.startswith(failed) for line in obs.splitlines()):
            errors.append("observation " + label + " reported failure")
        elif not any(line.startswith(marker) for line in obs.splitlines()):
            errors.append("missing " + marker)
        else:
            summary.append("observation " + label if fixture or key == "s" else marker)
    if env.get("CC_SCENE_CYCLE") == "1":
        events = read("lifecycle.txt")
        if not re.search(r"background value=37 resets=0[\s\S]*active value=37 resets=0", events):
            errors.append("scene failed to retain state through suspend/resume")
        if "obs stats background" not in diagnostics:
            errors.append("missing background observation statistics")
    if env.get("CC_CRAWL") == "1":
        log = read("crawl.log")
        screens = re.findall(r"(?m)^\d+\t[0-9a-f]+\tscreen\t(\d+)\t", log)
        actions = re.findall(r"(?m)^([0-9]+)\t[0-9a-f]+\taction\t", log)
        edges = re.findall(r"(?m)^([0-9]+)\t[0-9a-f]+\tedge\t", log)
        ended = re.findall(r"(?m)^\d+\t[0-9a-f]+\tdone\t(.+)$", log)
        if not screens or not actions or actions != edges or len(ended) != 1 or ended[0] not in {"budget", "exhausted"}:
            errors.append("incomplete traversal")
        if any(not (folder/f"screen_{n}.png").is_file() or not read(f"screen_{n}.txt").strip() for n in screens):
            errors.append("missing screen image or accessibility labels")
        elif any((folder/f"screen_{a}.png").read_bytes() == (folder/f"screen_{b}.png").read_bytes()
                 for a, b in zip(screens, screens[1:])):
            errors.append("identical images recorded for distinct screen inventories")
        if re.search(r"\tanomaly\t(?:solid-window|no-labels|missing-png|stale-frame)\b", log):
            errors.append("empty or stale screen in traversal")
    if env.get("CC_ROUTE") == "1" and env.get("CC_ROUTE_SCRIPT"):
        script = read("route.txt")
        failures = re.findall(r"(?m)\[(?:wait|script|tap|shot)\] [^\n]*(?:TIMEOUT|unknown step|exception in|not found|activated=0|no window)", script)
        if "[script] done" not in script or failures:
            errors.append(f"route script incomplete or {len(failures)} unsuccessful steps")
        else:
            summary.append("route script completed")
    if env.get("CC_OBJC_INV") == "1":
        report, smoke = read("objc_gap.txt"), read("objc_smoke.txt")
        if (not re.search(r"unresolved pairs: \d+ of [1-9]\d* mandatory", report)
                or not re.search(r"STRONG-MISSING=0\b", report)
                or "PASS " not in smoke or re.search(r"FAIL |EXCEPTION", smoke)):
            errors.append("runtime class or smoke check incomplete")
        verify_log = read("objc_verify.txt")
        if not re.search(r"unreviewed gaps=0\b", verify_log) or not re.search(r"inventory or ABI errors=0\b", verify_log):
            errors.append("unreviewed Objective-C selector or ABI inventory failure")
        if env.get("CC_OBJC_PROTOCOLS") == "1" and not read("objc_unmatched.txt"):
            errors.append("missing Objective-C protocol classification")
    if env.get("CC_GLYPH") == "1":
        if "system-render-equal=1 samples=24" not in read("glyph.txt") or not (folder/"glyphs.png").is_file():
            errors.append("missing glyph comparison or system rendering changed")
        glyph = read("glyph.txt")
        sheets = re.findall(r"(?m)^nonempty=.*$", glyph)
        if not sheets or sheets[0] != "nonempty=48/48 logo-centered=2/2":
            errors.append("empty custom symbol or cropped logo in UIKit contact sheet")
        if env.get("CC_GLYPH_FULL") == "1":
            if (sheets[1:] != ["nonempty=48/48 logo-centered=2/2"] * 3 or
                    not all((folder/f"color_{i}.png").is_file() for i in range(3))):
                errors.append("incomplete or cropped color rendering modes")
            if not re.search(r"(?m)^catalog names=505 rendered=4545 missing=0 empty=0 offcenter=0\b", glyph):
                errors.append("incomplete, empty or off-center custom symbol catalog")
    return summary, errors


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    fixture = sys.argv[2:] == ["--fixture"]
    env = {k[13:]: v for k, v in os.environ.items() if k.startswith("SIMCTL_CHILD_")}
    if os.environ.get("CC_RESIGNED_ID"):
        env["CC_RESIGNED_ID"] = os.environ["CC_RESIGNED_ID"]
    summary, errors = verify(folder, env, fixture=fixture)
    prefix = "PASS " if fixture else "OK "
    report = "\n".join([prefix + s for s in summary] + ["FAIL " + s for s in errors])
    report += f"\n{len(errors)} failed checks. Review screenshots and per-test output separately.\n"
    filename = "fixture_checks.txt" if fixture else "checks.txt"
    (folder/filename).write_text(report, encoding="utf-8")
    print(report)
    sys.exit(bool(errors))
