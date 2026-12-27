#!/bin/bash
# Installed 342 simulator process only. No screenshots, dumps, input, or
# app log files in the artifact. Export just fixture check names and counts.
set -euo pipefail
udid=$1
bundle=$2
result=$3
raw=$(mktemp -d "$PWD/work/space.XXXXXXXX")
export SIMCTL_CHILD_CC_SIM_OFFLINE=1 SIMCTL_CHILD_CC_DUMP_AT=100000
export SIMCTL_CHILD_CC_SELFTEST=spacecontrol,spacebase,spaceapp,spacepath,library16,space16
xcrun simctl launch --stdout="$raw/out" --stderr="$raw/err" "$udid" "$bundle" > "$raw/launch"
pid=$(awk 'NR==1 {print $NF}' "$raw/launch")
[[ "$pid" =~ ^[1-9][0-9]*$ ]]
data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
alive=0
for ((i=0;i<75;++i)); do
  sleep 2
  alive=0
  kill -0 "$pid" 2>/dev/null || break
  alive=1
  if grep -q 'DONE spacepath ' "$raw/err" && grep -q 'DONE spacecontrol ' "$raw/err" && grep -q 'DONE spacebase ' "$raw/err" && grep -q 'DONE space16 ' "$raw/err" && grep -q 'DONE spaceapp ' "$raw/err" && grep -q 'DONE library16 ' "$raw/err"; then
    break
  fi
done
python3 - "$data" "$result" "$raw/err" "$alive" <<'PY'
import re
import sys
from pathlib import Path

data, dest, err = map(Path, sys.argv[1:4])
def read(file):
    return file.read_text(errors="replace") if file.is_file() else ""

log = read(err)
flags = {
    "offline": "[GPTCompat16] offline URL policy active" in log,
    "alive": sys.argv[4] == "1",
    "exports": not read(data / "Documents/GPTCompat16_missing.log").strip(),
    "diagnostics": not any(s in read(data / "Documents/GPTCompat16.log")
                           for s in ("uncaught ", "fatal signal=", "missing API:", "missing selector ")),
}
for test in ("spacecontrol", "spacebase", "spaceapp", "spacepath", "library16", "space16"):
    lines = read(data / f"tmp/cc_out/selftest_{test}.txt")
    if test in ("spacecontrol", "spacebase", "spaceapp", "spacepath"):
        # Fixed fields only. No unfiltered strings from the app or the UI.
        number = r"(-?\d+(?:\.\d+)?)"
        pattern = (r"(?m)^\[GPTCompat16\]\[selftest:" + test + r"\] (?:PASS|FAIL) (?:real|match|system)\.tab(\d+) "
                   r"(?:expected=(?:key and offset|native selection and visible offset|observed system selection) got=)?shown=(true|false) selected=(-?\d+) model=(-?\d+) page=(-?\d+)" +
                   "".join(" " + field + "=" + number for field in ("stored", "y", "first", "active", "inset", "height")) + "$")
        rows = re.findall(pattern, lines)
        (dest / (test + "_offsets.tsv")).write_text(
            "step\tshown\tselected\tmodel\tpage\tstored\ty\tfirst\tactive\tinset\theight\n" +
            "".join("\t".join(row) + "\n" for row in rows))
    checks = re.findall(r"(?m)^\[GPTCompat16\]\[selftest:" + test + r"\] (PASS|FAIL) ([\w.]+) ", lines)
    done = re.findall(r"(?m)\] DONE " + test + r" pass=(\d+) fail=(\d+)$", lines)
    flags[test] = bool(checks) and done == [(str(len(checks)), "0")] and all(k == "PASS" for k, _ in checks)
    (dest / (test + ".txt")).write_text("".join(f"{k} {n}\n" for k,n in checks))
    print(test, "checks", len(checks), "failed", [n for k,n in checks if k != "PASS"])
summary = "\n".join(f"{name}={int(value)}" for name,value in flags.items())
print(summary)
(dest / "space_checks.txt").write_text(summary + "\n")
sys.exit(0 if all(flags.values()) else 1)
PY
