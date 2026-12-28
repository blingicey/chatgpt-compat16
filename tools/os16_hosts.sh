#!/bin/bash
# Repeat independent fixture launches on one installed runtime. Each group
# boots a new device (different app container and preferences).
set -euo pipefail
IFS=, read -r -a groups <<< "$1"
failed=0
for group in "${groups[@]}"; do
  case "$group" in
    c) wait_s=133; dump=127; tests=renderread,obs,obsqueue,trailing,obsdiag,rootcancel,rootloop,rootstorm ;;
    d) wait_s=109; dump=103; tests='async,abi,map,diagnostics,webstore,obsswitch CC_TEST_OBS_SWITCH=1 CC_SAFETY_TEST=1' ;;
    g) wait_s=130; dump=120; tests=sectionmenu,listspacing,push,obspressure,logtag,tabdescriptor ;;
    h) wait_s=96;  dump=90;  tests=obsonce,onchange17,codexfocus ;;
    os) wait_s=165; dump=159; tests=arc16,os16ui,os16intents,early16,activity16,sweep16,bounce16,library16 ;;
    layout) wait_s=25; dump=20; tests=layout16 ;;
    url) wait_s=25; dump=20; tests=arc16 ;;
    offline) wait_s=52; dump=46; tests='layout16,offline16 CC_SIM_OFFLINE=1' ;;
    focus) wait_s=60; dump=54; tests=focusdiag ;;
    space) wait_s=50; dump=45; tests=space16 ;;
    margins) wait_s=36; dump=31; tests=margins ;;
    entry) wait_s=45; dump=40; tests=entry ;;
    controls) wait_s=24; dump=20; tests=controltouch ;;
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
    *) echo "Unknown fixture group: $group" >&2; exit 2 ;;
  esac
  [[ ! -e work/result/"$group" ]] || exit 2
  echo "== $SIM_RUNTIME fixture $group"
  HOST_GROUP="$group" WAIT="$wait_s" CC_DUMP_AT="$dump" EXTRA_ENV="CC_TEST_HOST=1 CC_SELFTEST=$tests" \
    bash tools/test_host.sh || failed=1
done
exit "$failed"
