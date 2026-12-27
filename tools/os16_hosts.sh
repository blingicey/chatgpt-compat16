#!/bin/bash
# Repeat independent fixture launches on one installed runtime. Each group
# boots a new device (different app container and preferences).
set -euo pipefail
IFS=, read -r -a groups <<< "$1"
# Keep layout16 in the full Claude matrix, including older seven-group requests.
if [[ "${APP:-}" == claude && ",$1," == *,claude,* && ",$1," == *,os,* && ",$1," != *,layout,* ]]; then
  groups+=(layout)
fi
failed=0
mkdir -p work/result
for group in "${groups[@]}"; do
  case "$group" in
    c) wait_s=133; dump=127; tests=renderread,obs,obsqueue,trailing,obsdiag,rootcancel,rootloop,rootstorm ;;
    d) wait_s=109; dump=103; tests='async,abi,map,diagnostics,webstore,obsswitch CC_TEST_OBS_SWITCH=1 CC_SAFETY_TEST=1' ;;
    g) wait_s=130; dump=120; tests=sectionmenu,listspacing,push,obspressure,logtag,tabdescriptor ;;
    h) wait_s=96;  dump=90;  tests=obsonce,onchange17,codexfocus ;;
    os) wait_s=165; dump=159; tests=arc16,os16ui,os16intents,early16,activity16,sweep16,bounce16,library16 ;;
    layout) wait_s=25; dump=20; tests=layout16 ;;
    url) wait_s=25; dump=20; tests=arc16 ;;
    profile) wait_s=100; dump=94; tests=objc342,std342,ui342,vision342 ;;
    claude) wait_s=315; dump=309; tests=claudesystem,claude_runtime,claudekit,claudeui,claudeauth,claudepreview,claudegap,claudeocr,claudesummary ;;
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
