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
    # A real live activity (a call in ChatGPT starts one). iOS 16.1 or later.
    activity) wait_s=80; dump=74; tests=activitylive16 ;;
    keychain) wait_s=30; dump=25; tests=keychain16,groupfolder16 ;;
    url) wait_s=25; dump=20; tests=arc16 ;;
    offline) wait_s=52; dump=46; tests='layout16,offline16 CC_SIM_OFFLINE=1' ;;
    focus) wait_s=60; dump=54; tests=focusdiag ;;
    space) wait_s=50; dump=45; tests=space16 ;;
    margins) wait_s=36; dump=31; tests=margins ;;
    entry) wait_s=45; dump=40; tests=entry ;;
    controls|controls2|controls3|controls4) wait_s=24; dump=20; tests=controltouch ;;
    taps) wait_s=24; dump=20; tests=taps16 ;;
    holds) wait_s=8; dump=6; tests=holdtap16 ;;
    repeat) wait_s=8; dump=6; tests=taprepeat16 ;;
    redirect) wait_s=60; dump=54; tests=redirect16,lazysource16 ;;
    drag) wait_s=24; dump=20; tests=sheetdrag ;;
    localtap) wait_s=55; dump=51; tests=codexlocaltap ;;
    touch) wait_s=24; dump=20; tests=codextouch ;;
    long) wait_s=66; dump=60; tests='composerlong,composerhit CC_SIM_OFFLINE=1' ;;
    parent) wait_s=52; dump=46; tests='composerparent CC_SIM_OFFLINE=1' ;;
    text) wait_s=145; dump=139; tests=reply12,reply13,fragment,replylight12,replylight13,replyreuse ;;
    # For a separate simulator per key-window test, request views,search.
    views) wait_s=100; dump=94; tests=style16,repr16,search16,styleresolve ;;
    search) wait_s=66; dump=60; tests=searchpresentation ;;
    # The two search fixtures both require the key window. Separate their
    # launches by three scheduler slots so neither interrupts the other.
    audit) wait_s=116; dump=110; tests=searchpresentation,style16,repr16,search16 ;;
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
