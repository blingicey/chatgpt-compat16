#!/bin/bash
# Repeat independent fixture launches on one installed runtime. Each group
# boots a new device (different app container and preferences).
set -euo pipefail
IFS=, read -r -a groups <<< "$1"
failed=0
mkdir -p work/result
for group in "${groups[@]}"; do
  case "$group" in
    c) wait_s=133; dump=127; tests=renderread,obs,obsqueue,trailing,obsdiag,rootcancel,rootloop,rootstorm ;;
    d) wait_s=109; dump=103; tests='async,abi,map,diagnostics,webstore,obsswitch CC_TEST_OBS_SWITCH=1 CC_SAFETY_TEST=1' ;;
    g) wait_s=130; dump=120; tests=sectionmenu,listspacing,push,obspressure,logtag,tabdescriptor ;;
    h) wait_s=96;  dump=90;  tests=obsonce,onchange17,codexfocus ;;
    os) wait_s=138; dump=132; tests=arc16,os16ui,os16intents ;;
    url) wait_s=60; dump=50; tests=claudegap ;;
    claude) wait_s=160; dump=154; tests=claudesystem,claude_runtime,claudekit,claudeui,claudeauth,claudepreview,claudegap,claudeocr ;;
    *) echo "Unknown fixture group: $group" >&2; exit 2 ;;
  esac
  [[ ! -e work/result/"$group" ]] || exit 2
  echo "== $SIM_RUNTIME fixture $group"
  started=$SECONDS
  printf '%s\tstart\t%s\n' "$group" "$(date -u +%T)" >> work/result/schedule.tsv
  rc=0
  HOST_GROUP="$group" WAIT="$wait_s" CC_DUMP_AT="$dump" EXTRA_ENV="CC_TEST_HOST=1 CC_SELFTEST=$tests" \
    bash tools/test_host.sh || rc=$?
  printf '%s\tend\t%s\t%s\t%s\n' "$group" "$(date -u +%T)" "$((SECONDS-started))" "$rc" >> work/result/schedule.tsv
  if ((rc)); then failed=1; fi
done
exit "$failed"
