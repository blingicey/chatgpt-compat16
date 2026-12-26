"""Run the S3 Library subset only. Export numeric ordinals and fixed status codes."""
import os
from pathlib import Path
import re
import subprocess
import sys
import time

from app_profile import profile, ROOT
from survey_launch import launch


SUBSETS = {"chatgpt328": (226, 112561), "chatgpt342": (231, 114067)}
RESULTS = set("""OK NULLTYPE NULLCLASS NULLPROTO NULLRESULT CONFNULL ASSOCNULL
ACONFNULL SKIPGENERIC SKIPDEP SKIP MISSING NULLCALL DIED HUNG TIMEOUT SIGNAL
SIGSEGV SIGBUS SIGTRAP SIGILL SIGABRT SIGFPE SIGSYS""".split())
STAGES = set("start decode accessor objcmeta conforms getwt assoc-ref assoc aconf-subject aconf".split())


def selection(app):
    expected, total = SUBSETS[app]
    source = ROOT / "shim" / ("Library" + app[-3:] + ".inc")
    numbers = source.read_text(encoding="ascii").strip().removesuffix(",")
    ids = [int(x) for x in numbers.split(",")]
    if len(ids) != expected or ids != sorted(set(ids)) or ids[0] < 0 or ids[-1] >= total:
        raise ValueError("invalid selection")
    return ids, total


def read(folder, name):
    path = folder / name
    return path.read_text(encoding="utf8", errors="replace") if path.is_file() else ""


def status(folder):
    word = read(folder, "survey_status.txt").split(" ", 1)[0]
    return word if word in ("DONE", "BROKEN", "BROKEN_SELECTION", "BUDGET",
                            "RUNNING", "PARTIAL") else "NO_STATUS"


def export(folder, result, ids, total, elapsed):
    # Do not copy raw rows, diagnostic logs, crash details, names or checkpoint.
    state = status(folder)
    rows = {}
    errors = set()
    if state != "DONE":
        errors.add(state)
    for line in read(folder, "survey.tsv").splitlines():
        parts = line.split("\t", 5)
        if (len(parts) != 6 or parts[:2] != ["S3", "ChatGPT"] or
                not parts[2].isascii() or not parts[2].isdigit() or len(parts[2]) > 6 or
                int(parts[2]) not in ids or int(parts[2]) in rows):
            errors.add("UNEXPECTED_ROW")
            continue
        code = parts[3] if parts[3] in RESULTS else "UNKNOWN"
        stage = re.match(r"stage=([a-z-]+)(?:[:;]|$)", parts[5])
        step = stage[1] if stage and stage[1] in STAGES else "-"
        rows[int(parts[2])] = (code, step)
    lines = ["index\tresult\tstage"]
    passed = 0
    for idx in ids:
        code, step = rows.get(idx, ("NOT_RUN", "-"))
        if code == "OK":
            passed += 1
        elif code != "NOT_RUN":
            print(f"Library S3 {idx} {code} {step}")
        lines.append(f"{idx}\t{code}\t{step}")
    if passed != len(ids):
        errors.add("INCOMPLETE")
    summary = read(folder, "survey_summary.txt")
    n = len(ids)
    if not re.match(rf"survey DONE: launches=1 forks=0 .* aconf=1 .* picks={n} ", summary):
        errors.add("SUMMARY")
    units = [line.split("\t") for line in summary.splitlines() if re.match(r"^\d+\t", line)]
    if len(units) != 1 or units[0][:10] != [
            "0", "S3", "ChatGPT", str(total), str(n), "0", "0", "0", "0", str(total - n)]:
        errors.add("UNIT")
    witness = re.search(r"S3 associated types resolved: (\d+); associated conformances resolved: (\d+), "
                        r"not attempted \(subject could not be resolved\): (\d+)", summary)
    counts = tuple(map(int, witness.groups())) if witness else (-1, -1, -1)
    if counts != (n, n, 0):
        errors.add("WITNESSES")
    verdict = ",".join(sorted(errors)) if errors else "PASS"
    message = (f"Library S3 {verdict} ok={passed}/{n} assoc={counts[0]} "
               f"aconf={counts[1]} skipped={counts[2]} elapsed_ms={elapsed}")
    print(message)
    (result / "library_metadata.tsv").write_text("\n".join(lines) + "\n", encoding="ascii")
    (result / "library_metadata.txt").write_text(message + "\n", encoding="ascii")
    return int(bool(errors))


def run(udid, result):
    app = os.environ["APP"]
    ids, total = selection(app)
    bundle = profile(app)
    start = time.monotonic()
    for key in list(os.environ):
        if key.startswith("SIMCTL_CHILD_"):
            del os.environ[key]

    def container(kind):
        path = subprocess.check_output(
            ["xcrun", "simctl", "get_app_container", udid, bundle["BUNDLE_ID"], kind],
            stderr=subprocess.DEVNULL, text=True, timeout=20).strip()
        if not Path(path).is_absolute() or not Path(path).is_dir():
            raise ValueError("no container")
        return Path(path)

    installed = container("app")
    shim = (installed / "Frameworks/libGPTCompat16.dylib").read_bytes()
    if b"CC_SURVEY_LIBRARY\0" not in shim or b"GPTCSurveyBoot\0" not in shim:
        raise ValueError("missing simulator survey")
    deps = subprocess.check_output(["xcrun", "otool", "-L", installed / bundle["EXE"]],
                                   stderr=subprocess.DEVNULL, timeout=20)
    if b"@rpath/libGPTCompat16.dylib " not in deps:
        raise ValueError("missing simulator library")
    data = container("data") / "tmp"
    folder = data / "cc_out"
    if folder.exists() or (data / "cc_survey.state").exists():
        raise ValueError("expected a fresh simulator")
    folder.mkdir(parents=True)
    os.environ.update(SIMCTL_CHILD_CC_SURVEY="1library", SIMCTL_CHILD_CC_SURVEY_LIBRARY=app[-3:],
                      SIMCTL_CHILD_CC_SURVEY_PHASES="3", SIMCTL_CHILD_CC_SURVEY_IMAGES="ChatGPT",
                      SIMCTL_CHILD_CC_SURVEY_ACONF="1", SIMCTL_CHILD_CC_SURVEY_VERBOSE="1",
                      SIMCTL_CHILD_CC_SURVEY_TIMEOUT="5", SIMCTL_CHILD_CC_SURVEY_BUDGET="35")
    launch(udid, folder)
    if status(folder) == "RUNNING":
        # Only harvest the interrupted item's status. No second traversal.
        os.environ["SIMCTL_CHILD_CC_SURVEY_REPORT_ONLY"] = "1"
        launch(udid, folder)
    return export(folder, result, ids, total, int(1000 * (time.monotonic() - start)))


if __name__ == "__main__":
    output = Path(sys.argv[2])
    try:
        sys.exit(run(sys.argv[1], output))
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        print("Library S3 setup or collection failed")
        (output / "library_metadata.txt").write_text("Library S3 ERROR\n", encoding="ascii")
        sys.exit(1)
