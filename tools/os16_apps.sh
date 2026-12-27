#!/bin/bash
# Sourced after signing once. Each group gets a clean simulator and a
# separate evidence directory. No input, app state or OS process is shared.
IFS=, read -r -a groups <<< "$1"
source tools/relaunch.sh
failed=0
for group in "${groups[@]}"; do
  case "$group" in
    meta) EXTRA_ENV="CC_LIBRARY_META=1" ;;
    relaunch) WAIT=30; CC_DUMP_AT=100000; EXTRA_ENV='CC_BARE=1' ;;
    bare) WAIT=60; CC_DUMP_AT=54; EXTRA_ENV='CC_BARE=1' ;;
    sediment) WAIT=40; CC_DUMP_AT=34; EXTRA_ENV='CC_BARE=1 CC_SIM_OFFLINE=1 CC_SELFTEST=sediment' ;;
    long) WAIT=66; CC_DUMP_AT=60; EXTRA_ENV='CC_BARE=1 CC_SIM_OFFLINE=1 CC_SELFTEST=composerlong,composerhit' ;;
    parent) WAIT=52; CC_DUMP_AT=46; EXTRA_ENV='CC_BARE=1 CC_SIM_OFFLINE=1 CC_SELFTEST=composerparent' ;;
    a) WAIT=236; CC_DUMP_AT=230; EXTRA_ENV='CC_QUICK=1 CC_SELFTEST=scene,witness,abi,backfill,lazy,lazyread,obs,obsnav,obssheet,renderread,scroll,stackids,edgehold,targetmotion,targets,sceneprompt,chart,private16,metal16,scrollintent,rowalign,rowidentity CC_SCENE_CYCLE=1' ;;
    b) WAIT=260; CC_DUMP_AT=251; EXTRA_ENV='CC_SELFTEST=lazy,lazyread,obs,obsnav,obssheet,tabrows,targets,tabs,async,backfill,abi,scroll,objc,modifiers,toolbar,witness,objclife,composer,daily,border,styleresolve CC_SAFETY_TEST=1 CC_QUICK=1' ;;
    f) WAIT=200; CC_DUMP_AT=194; EXTRA_ENV='CC_QUICK=1 CC_SELFTEST=containerrows,containervalues,scrollanchor,scrollsettle,scrollmeasure,traits,relativeframe,tabreplacement,links,labelinputs,labelhidden,textmenu,datecontext,selection,gesturelocation' ;;
    *) echo "Unknown application group: $group" >&2; exit 2 ;;
  esac
  [[ ! -e "$R/$group" ]] || exit 2
  mkdir -p "$R/$group" || exit 2
  cp "$R/runtime.txt" "$R/$group/"
  echo "== $APP $SIM_RUNTIME app $group"
  if [[ "$group" == relaunch ]]; then
    R="$R/$group" W="$W/$group" relaunch_app || failed=1
  else
    R="$R/$group" W="$W/$group" CC_TAPS=none run_app || failed=1
  fi
done
exit "$failed"
