#!/bin/bash
# Called after installation by sim_run.sh with CC_SURVEY=1. All state is private
# to this simulator. The binary checkpoint must never enter the artifact.
set -euo pipefail
UDID=$1
R=$2
DATA=$(xcrun simctl get_app_container "$UDID" com.openai.chat data)
D="$DATA/tmp/cc_out"
mkdir -p "$D"
export SIMCTL_CHILD_CC_SURVEY=1
cap=${SIMCTL_CHILD_CC_SURVEY_RELAUNCHES:-80}
start=$SECONDS
status=""
last=""
stalled=0
for ((i=1; i<=cap; i++)); do
  if (( SECONDS-start > 720 )); then echo 'wall limit reached'; break; fi
  # simctl --console returns on app exit. Each item has its own in-process
  # alarm, with a host-side timeout for stalls before the first item.
  python3 - "$UDID" <<'PY'
import subprocess,sys
base=['xcrun','simctl']
try:
    subprocess.run(base+['launch','--console',sys.argv[1],'com.openai.chat'],
                   timeout=100,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
except subprocess.TimeoutExpired:
    subprocess.run(base+['terminate',sys.argv[1],'com.openai.chat'],capture_output=True,timeout=10)
PY
  status=$(cat "$D/survey_status.txt" 2>/dev/null || true)
  rows=$(wc -l < "$D/survey.tsv" 2>/dev/null || echo 0)
  echo "$i $status failures=$rows" | tee -a "$R/launches.txt"
  case "$status" in DONE*|BROKEN*) break;; esac
  key="${status%% launches=*}:$rows"
  if [[ "$key" == "$last" ]]; then
    stalled=$((stalled+1))
    if (( stalled >= 3 )); then echo "no progress"; break; fi
  else stalled=0; fi
  last=$key
  sleep 0.3
done
if [[ "$status" != DONE* && "$status" != BROKEN* ]]; then
  # Harvest the final fault and ask the image enumerator to account for
  # unvisited items without running another metadata accessor.
  SIMCTL_CHILD_CC_SURVEY_REPORT_ONLY=1 python3 - "$UDID" <<'PY'
import subprocess,sys
try:
    subprocess.run(['xcrun','simctl','launch','--console',sys.argv[1],'com.openai.chat'],
                   timeout=35,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
except subprocess.TimeoutExpired:
    print('Unable to retrieve final counts')
PY
fi
for f in "$D"/survey*.txt "$D"/survey.tsv; do
  [[ -f "$f" ]] && cp "$f" "$R/"
done
python3 tools/survey_report.py "$R" work/imports | tee "$R/survey.md"
[[ "$status" == DONE* ]]
