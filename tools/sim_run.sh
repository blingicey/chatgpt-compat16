#!/bin/bash
# Patch the decrypted IPA (profile release asset "orig.ipa"), retarget it to the iOS Simulator, run it on an
# iOS 16 simulator and collect: stdout/stderr, unified log, crash reports, missing-API log, screenshot.
# Needs: build/iphonesimulator/*.dylib, SIM_RUNTIME (default 16.4) installed, GH_TOKEN.
set -uo pipefail
cd "$(dirname "$0")/.."
source tools/app_profile.sh || exit 1
# "CC_DEVICE=iPhone_14_Pro_Max": another phone model, in every group (underscores for spaces).
if [[ " ${EXTRA_ENV:-} " =~ " CC_DEVICE="([A-Za-z0-9_]+)" " ]]; then
  export CC_DEVICE_NAME="${BASH_REMATCH[1]//_/ }"
  EXTRA_ENV=" $EXTRA_ENV "; EXTRA_ENV="${EXTRA_ENV/ CC_DEVICE=${BASH_REMATCH[1]} / }"
  EXTRA_ENV="${EXTRA_ENV# }"; export EXTRA_ENV="${EXTRA_ENV% }"
fi
# "CC_RESIGNED=1": as a side-loading tool leaves the app, with another identifier, without its shared folder and keychain
# groups, and with a library of the tool named in the program.
resigned=0
if [[ " ${EXTRA_ENV:-} " == *" CC_RESIGNED=1 "* ]]; then
  resigned=1; BUNDLE_ID=org.compat16.resigned.$APP_ID; SIM_ENT_KEYS=none; export CC_RESIGNED_ID=$BUNDLE_ID
  EXTRA_ENV=" $EXTRA_ENV "; EXTRA_ENV="${EXTRA_ENV/ CC_RESIGNED=1 / }"
  EXTRA_ENV="${EXTRA_ENV# }"; export EXTRA_ENV="${EXTRA_ENV% }"
  # The other runs look the app up by its own identifier.
  if [[ "$EXTRA_ENV" != CC_CLAUDE_RUNS=1 && "$EXTRA_ENV" != CC_CLAUDE_PROBES=all && ! "$EXTRA_ENV" =~ ^CC_APP_GROUPS=(bare|a|b|f)(,(bare|a|b|f))*$ ]]; then
    echo "::error::CC_RESIGNED=1 goes with CC_CLAUDE_RUNS=1, CC_CLAUDE_PROBES=all or CC_APP_GROUPS=bare,a,b,f only"; exit 2
  fi
fi
if [[ " ${EXTRA_ENV:-} " == *" CC_TEST_HOST=1 "* ]]; then
  if [[ "$EXTRA_ENV" == *CC_OS_GROUPS=* && ! " $EXTRA_ENV " =~ " CC_OS_GROUPS="([a-z0-9,]+)" " ]]; then
    echo "::error::CC_OS_GROUPS not understood"; exit 2
  fi
  if [[ " $EXTRA_ENV " =~ " CC_OS_GROUPS="([a-z0-9,]+)" " ]]; then
    exec bash tools/os16_hosts.sh "${BASH_REMATCH[1]}"
  fi
  exec bash tools/test_host.sh
fi
W=work; R=$W/result
# The Space run starts in a fresh CI checkout. Retain the simulator build
# report so the export count is auditable beside the runtime checks.
if [[ " ${EXTRA_ENV:-} " != *" CC_SPACE_OFFLINE=1 "* ]]; then rm -rf "$W"; fi
mkdir -p "$R"
source tools/sim_runtime.sh || exit 1
require_sim_runtime > "$R/runtime.txt" || exit 1
# test input lives in a private repo (this repo is public); ASSETS_TOKEN = read-only token for it
source tools/sim_bundle.sh || exit 1
rm -rf "$APP_DIR/PlugIns" "$APP_DIR/Extensions" "$APP_DIR/Watch"
if [[ -n "$cgf" && ( " ${EXTRA_ENV:-} " == *" CC_BARE=1 "* || " ${EXTRA_ENV:-} " == *" CC_APP_GROUPS="* ) ]]; then
  python3 tools/library_title.py "${cgf%/*}/Assets_Assets.bundle/CompressedStrings" > "$R/library_title.txt" || echo "Library label check unavailable"
fi
if [[ -n "$cgf" && " ${EXTRA_ENV:-} " == *" CC_ROUTE=1 "* ]]; then
  python3 tools/abi_context.py "$cgf" > "$R/abi_context.txt"
  python3 tools/route_preview.py "$APP_DIR/$EXE" "$cgf" > "$R/ui_entrypoints.txt"
fi
if [[ " ${EXTRA_ENV:-} " == *" CC_OBJC_PROTOCOLS=1 "* ]]; then
  ui_targets=()
  for kv in "${targets[@]}"; do ui_targets+=("$APP_DIR/${kv#*=}"); done
  python3 tools/objc_ui.py "${ui_targets[@]}" > "$R/objc_ui.txt" || exit 1
fi
# diagnostics: how the custom symbol that draws only a corner on iOS 16 is stored (asset metadata only)
CAR="${cgf%/*}/Assets_Assets.bundle/Assets.car"
[[ " ${EXTRA_ENV:-} " != *" CC_SPACE_OFFLINE=1 "* && -n "$cgf" && -f "$CAR" ]] && xcrun assetutil --info "$CAR" 2>/dev/null | python3 -c '
import json, sys, collections
d = json.load(sys.stdin)
with open("work/glyph_names.txt", "w") as f:
    for name in sorted({x.get("Name", "") for x in d if x.get("AssetType") == "Vector Glyph"}):
        if name.startswith("OpenAI/Symbols/"): print(name, file=f)
print(dict(collections.Counter(x.get("AssetType", "?") for x in d)))
for x in d:
    n = str(x.get("Name", ""))
    if "openai-logo-regular-lg" in n or "WordmarkStandalone" in n: print(json.dumps(x))
vg = [x for x in d if "lyph" in str(x.get("AssetType", ""))]
print("vector glyph renditions:", len(vg), "names:", len({x.get("Name") for x in vg}))
print(collections.Counter(json.dumps({k: x.get(k) for k in ("Glyph Weight", "Glyph Size", "Template Mode", "DeploymentTarget", "Compression", "Scale")}) for x in vg).most_common(12))
' > $R/assets_logo.txt 2>&1
if [ -f "$W/glyph_names.txt" ] && [[ " ${EXTRA_ENV:-} " == *" CC_GLYPH=1 "* ]]; then
  cp "$W/glyph_names.txt" "$APP_DIR/cc_glyph_names.txt"
fi
codesign -d --entitlements :- "$APP_DIR/$EXE" > $W/ent.plist 2>/dev/null || true
# simulator: drop entitlements that need provisioning
/usr/libexec/PlistBuddy -c 'Print' $W/ent.plist > /dev/null 2>&1 || echo '<plist version="1.0"><dict/></plist>' > $W/ent.plist

case " ${EXTRA_ENV:-} " in
  *" CC_SURVEY=1 "*)
    [[ -z "$cgf" ]] || python3 tools/assoc_context.py "$cgf" > "$R/assoc_context.txt" || echo "associated type inventory unavailable"
    # Classify against the original bind flags, before patching makes imports weak.
    python3 tools/macho_scan.py "$APP_DIR" > "$W/import-summary.txt" || exit 1
    mkdir -p "$W/imports"
    find "$APP_DIR" -name '*.imports.txt' | while read -r file; do
      mv "$file" "$W/imports/$(basename "$(dirname "$file")").imports.txt"
    done ;;
esac

for kv in "${targets[@]}"; do
  k=${kv%%=*}; f="$APP_DIR/${kv#*=}"
  python3 tools/patch_bin.py "$f" "$f.p" "$APP_DATA/genuine_$k.tsv" "$APP_DATA/relocated_$k.tsv" | tail -2 || exit 1
  mv "$f.p" "$f" || exit 1
done
if [[ $resigned == 1 ]]; then
  python3 tools/program_header.py "$APP_DIR/$EXE" --add @executable_path/Frameworks/SignedByATool.dylib || exit 1
fi
cp build/iphonesimulator/libGPTCompat16.dylib build/iphonesimulator/libswiftObservation.dylib \
   build/iphonesimulator/libswiftSynchronization.dylib "$APP_DIR/Frameworks/"
plists=("$APP_DIR/Info.plist" "$APP_DIR"/Frameworks/*.framework/Info.plist)
python3 tools/compat_plist.py --app "$APP" --simulator "${plists[@]}" || exit 1
if [[ $resigned == 1 ]]; then plutil -replace CFBundleIdentifier -string "$BUNDLE_ID" "$APP_DIR/Info.plist" || exit 1; fi
# Check the staged deployment target without changing the package policy.
if [[ "$APP" == claude ]]; then
  [[ $(plutil -extract MinimumOSVersion raw "$APP_DIR/Info.plist") == 16.0 ]] || exit 1
fi
for p in "${plists[@]}"; do
  plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$p" 2>/dev/null
  plutil -replace DTPlatformName -string iphonesimulator "$p" 2>/dev/null
done
find "$APP_DIR" -type f -exec python3 tools/replatform.py {} + > "$R/replatform.txt" || exit 1
find "$APP_DIR/Frameworks" -name '*.dylib' -exec codesign -f -s - {} \; 2>&1 | tail -3
for fw in "$APP_DIR"/Frameworks/*.framework; do codesign -f -s - "$fw" 2>&1 | tail -1; done
/usr/libexec/PlistBuddy -c 'Print' $W/ent.plist > /dev/null 2>&1
# Preserve the source bundle's own shared containers on profiles that need
# them. No group identifier is inferred or logged. Explicit test inputs win.
if [[ "${SIM_APP_GROUPS:-0}" == 1 && -z "${SIM_ENT_KEYS:-}" ]]; then
  SIM_ENT_KEYS=com.apple.security.application-groups
  /usr/libexec/PlistBuddy -c "Print :$SIM_ENT_KEYS" "$W/ent.plist" > /dev/null 2>&1 ||
    { echo "Missing required app group declaration" >&2; exit 1; }
fi
for k in ${SIM_ENT_KEYS:-}; do
  /usr/libexec/PlistBuddy -x -c "Print :$k" $W/ent.plist > $W/k.plist 2>/dev/null || continue
  /usr/libexec/PlistBuddy -c "Delete :$k" $W/sim_ent.plist > /dev/null 2>&1
  /usr/libexec/PlistBuddy -c "Add :$k string x" $W/sim_ent.plist > /dev/null 2>&1   # placeholder, replaced below
  python3 - $W/sim_ent.plist $W/k.plist $k <<'PY'
import plistlib, sys
d = plistlib.load(open(sys.argv[1], 'rb')); d[sys.argv[3]] = plistlib.load(open(sys.argv[2], 'rb'))
plistlib.dump(d, open(sys.argv[1], 'wb'))
PY
done
codesign -f -s - --entitlements $W/sim_ent.plist "$APP_DIR" 2>&1 | tail -2
if [[ "$APP" == claude && "${SIM_ENT_KEYS:-}" == com.apple.security.application-groups ]]; then
  codesign -d --entitlements :- "$APP_DIR" > "$W/signed.plist" 2>/dev/null || exit 1
  python3 - "$W/ent.plist" "$W/signed.plist" > "$R/groups.txt" <<'PY' || exit 1
import plistlib, sys
def groups(path):
    with open(path, 'rb') as f:
        return plistlib.load(f).get('com.apple.security.application-groups')
original, signed = map(groups, sys.argv[1:])
if not isinstance(original, list) or not original or original != signed:
    raise SystemExit("App group declaration differs after simulator signing")
print("original app groups preserved", len(signed))
PY
else
  codesign -d --entitlements :- "$APP_DIR" > /dev/null 2>&1
fi

# Run the already signed bundle. Keep exported SIMCTL_CHILD flags local to
# each installation, even when one job tests several fresh devices.
run_app() (
if [[ "$APP" == claude ]]; then
  export SIMCTL_CHILD_CC_CLAUDE_OFFLINE=1
fi
device="iPhone 14"
if [[ " ${EXTRA_ENV:-} " == *" CC_LIBPAGE=1 "* ]]; then device="iPhone 11 Pro Max"; fi
if [[ -n "${CC_DEVICE_NAME:-}" ]]; then device="$CC_DEVICE_NAME"; fi
UDID=$(xcrun simctl create t16 "$device" "$SIM_ID") || exit 1
trap 'xcrun simctl shutdown "$UDID" || true' EXIT
if [[ -n "${CLAUDE_CASE:-}" ]]; then
  W="work/$CLAUDE_CASE"; R="work/result/$CLAUDE_CASE"
  mkdir -p "$R" || exit 1
  cp work/result/runtime.txt "$R/" || exit 1
  echo "case=$CLAUDE_CASE wait=$WAIT dump_at=$CC_DUMP_AT taps=$CC_TAPS $EXTRA_ENV" > "$R/case.txt"
fi
xcrun simctl boot "$UDID" && xcrun simctl bootstatus "$UDID" -b > /dev/null || exit 1
if [[ " ${EXTRA_ENV:-} " == *" CC_LIBSYSTEM=1 "* ]]; then
  bash tools/os16_device_probe.sh "$UDID" "$R/libsystem.tsv" || echo "libSystem probe incomplete" >&2
fi
xcrun simctl install "$UDID" "$APP_DIR" 2>&1 | tee $R/install.txt || exit 1
if [[ "$APP" == claude && " ${EXTRA_ENV:-} " =~ \ CC_CLAUDE_PROBES=(core|all|web|types|icons)\  ]]; then
  cases=(chat load)
  if [[ "${BASH_REMATCH[1]}" == web ]]; then cases=(web); fi
  if [[ "${BASH_REMATCH[1]}" == types ]]; then cases=(types); export SIMCTL_CHILD_OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES; fi
  if [[ "${BASH_REMATCH[1]}" == all ]]; then cases+=(empty query plot values views web rows cursor icons); fi
  if [[ "${BASH_REMATCH[1]}" == icons ]]; then cases=(icons); fi
  # A fresh process per metadata family. Keep these out of the three
  # uninstrumented lifecycle cases, and never tap or supply app data.
  failed=0
  for kind in "${cases[@]}"; do
    dest="$R/$kind"; raw="$W/raw/$kind"; mkdir -p "$raw" "$dest"
    SIMCTL_CHILD_CC_BARE=1 SIMCTL_CHILD_CC_TAPS="" SIMCTL_CHILD_CC_DUMP_AT=100000 \
    SIMCTL_CHILD_CC_CLAUDE_PROBE="$kind" xcrun simctl launch \
      --stdout="$PWD/$raw/stdout.txt" --stderr="$PWD/$raw/stderr.txt" "$UDID" "$BUNDLE_ID" > "$dest/launch.txt" || exit 1
    pid=$(awk '/: [0-9]+$/ {print $NF}' "$dest/launch.txt" | tail -1)
    [[ "$pid" =~ ^[0-9]+$ ]] || exit 1
    # A loaded runner can spend a whole minute in dyld before even
    # reaching the shim constructor. Give that phase its own bounded
    # budget. A missing DONE after startup still fails the case.
    started=$SECONDS
    entered=-1
    limit=75
    if [[ "$kind" == web ]]; then limit=180; fi
    if [[ "$kind" == types ]]; then limit=2400; fi
    for ((t=0; t<90+limit; ++t)); do
      sleep 1
      if (( entered<0 )) && grep -qF '[GPTCompat16] loaded' "$raw/stderr.txt" 2>/dev/null; then
        entered=$((SECONDS-started))
      fi
      grep -qF "[pack] DONE $kind " "$raw/stderr.txt" 2>/dev/null && break
      if (( entered>=0 && SECONDS-started-entered>=limit )); then break; fi
      if (( t>5 )) && ! kill -0 "$pid" 2>/dev/null; then break; fi
    done
    printf 'loaded=%s total=%s\n' "$entered" "$((SECONDS-started))" > "$dest/timing.txt"
    if ! grep -qF "[pack] DONE $kind " "$raw/stderr.txt" 2>/dev/null; then
      sample "$pid" 1 -file "$raw/sample.txt" >/dev/null 2>&1 || true
      xcrun simctl spawn "$UDID" launchctl list | grep -Fi "$BUNDLE_ID" > "$dest/running.txt"
    fi
    python3 tools/sim_evidence.py "$raw" "$dest" || exit 1
    grep -qF "offline Foundation fixture active" "$dest/stderr.txt" || failed=1
    grep -F "[pack]" "$dest/stderr.txt" || true
    grep -qF "[pack] DONE $kind fail=0" "$dest/stderr.txt" || failed=1
    if ! kill -0 "$pid" 2>/dev/null; then
      failed=1
      sleep 10
      for f in ~/Library/Logs/DiagnosticReports/"$EXE"*.ips; do
        [ -f "$f" ] && python3 tools/ips_summary.py "$f" >> "$dest/crash_summary.txt"
      done
    else
      xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
    fi
    sleep 2
  done
  if (( failed )); then
    for f in ~/Library/Logs/DiagnosticReports/"$EXE"*.ips; do
      [ -f "$f" ] && python3 tools/ips_summary.py "$f" >> "$R/all_crashes.txt"
    done
  fi
  exit "$failed"
fi
if [[ " ${EXTRA_ENV:-} " == *" CC_SPACE_OFFLINE=1 "* ]]; then
  [[ "$APP" == chatgpt342 && " ${EXTRA_ENV:-} " == *" CC_SIM_OFFLINE=1 "* ]] || exit 2
  bash tools/space_offline.sh "$UDID" "$BUNDLE_ID" "$R"
  exit $?
fi
if [[ " ${EXTRA_ENV:-} " == *" CC_LIBRARY_META=1 "* ]]; then
  bash tools/library_metadata.sh "$UDID" "$R"
  exit $?
fi
for kv in ${EXTRA_ENV:-}; do export "SIMCTL_CHILD_$kv"; done   # extra switches for the app (sim.yml input "extra")
if [ "${SIMCTL_CHILD_CC_SURVEY:-0}" = 1 ]; then
  exec bash tools/survey_run.sh "$UDID" "$R"
fi
mkdir -p "$W/raw"
touch "$W/raw/launch-start"
START=$(date +%s)
# extra "CC_BARE=1": start the app the way a device does. No SwiftUI view-debug mode, no accessibility
# automation, no scripted tap, no UI dump.
if [ "${SIMCTL_CHILD_CC_BARE:-0}" = 1 ]; then
  CC_TAPS=; CC_DUMP_AT=100000
elif [ "${SKIP_SWIFTUI_VIEWDEBUG:-0}" = 1 ]; then
  # Keep the UI dump and scripted interactions, but skip private SwiftUI
  # graph traversal on builds where it aborts in AttributeGraph.
  export SIMCTL_CHILD_CC_SKIP_SWIFTUI_VIEWDEBUG=1
else
  export SIMCTL_CHILD_SWIFTUI_VIEW_DEBUG=${VIEW_DEBUG:-27}
fi
if [[ "$APP" == claude && "${CLAUDE_CASE:-}" == welcome ]]; then export SIMCTL_CHILD_CC_MAIN_WATCH=1; fi
SIMCTL_CHILD_CC_TAPS="${CC_TAPS:-}" SIMCTL_CHILD_CC_DUMP_AT="${CC_DUMP_AT:-15}" SIMCTL_CHILD_CC_FAKE_DC="${CC_FAKE_DC:-0}" \
  xcrun simctl launch --stdout=$PWD/$W/raw/stdout.txt --stderr=$PWD/$W/raw/stderr.txt $UDID "$BUNDLE_ID" 2>&1 | tee $R/launch.txt
if [[ "${SIMCTL_CHILD_CC_MAIN_WATCH:-}" == 1 ]]; then
  python3 tools/main_watch.py "$(awk 'END{print $NF}' "$R/launch.txt")" "$W/raw/stderr.txt" "$R/main_watch.txt" &
  watcher=$!
fi
cycle_status=0
if [ "${SIMCTL_CHILD_CC_SCENE_CYCLE:-0}" = 1 ]; then cycle_status=1; fi
for ((t = 10; t < ${WAIT:-45}; t += 10)); do   # timeline screenshots
  sleep 10
  if [[ "${SIMCTL_CHILD_CC_SCENE_CYCLE:-0}" == 1 && "$t" == 20 ]]; then
    # Keep the old process and its log descriptors. A new process is a failure.
    pid_before=$(pgrep -f "$process_pattern" | head -1)
    if [[ -z "$pid_before" ]]; then echo "process absent before cycle" > "$R/cycle.txt"; break; fi
    if ! xcrun simctl launch "$UDID" com.apple.Preferences >/dev/null; then
      echo "failed to background app" > "$R/cycle.txt"; break
    fi
    sleep 4
    if ! xcrun simctl launch "$UDID" "$BUNDLE_ID" >/dev/null; then
      echo "failed to foreground app" > "$R/cycle.txt"; break
    fi
    pid_after=$(pgrep -f "$process_pattern" | head -1)
    if [[ "$pid_before" != "$pid_after" ]]; then
      echo "original process did not survive foreground transition" > "$R/cycle.txt"; break
    fi
    echo "same process before and after foreground transition" > "$R/cycle.txt"
    cycle_status=0
  fi
  if ! pgrep -f "$process_pattern" >/dev/null; then break; fi
  xcrun simctl io $UDID screenshot $R/shot_$(printf %02d $t).png > /dev/null 2>&1
done
if (( t >= ${WAIT:-45} )); then sleep $(( ${WAIT:-45} - t + 10 )); fi
if [[ -n "${watcher:-}" ]]; then kill "$watcher" 2>/dev/null || true; wait "$watcher" || true; fi
xcrun simctl io $UDID screenshot $R/screen.png > /dev/null 2>&1
APID=$(pgrep -f "$process_pattern" | head -1)
if [ -n "$APID" ]; then  # where is the app waiting? thread stacks + Swift task tree
  sample $APID 2 -file $W/raw/sample.txt > /dev/null 2>&1
  SI=$(xcrun --find swift-inspect 2>/dev/null); echo "swift-inspect: ${SI:-none}" > $W/raw/concurrency.txt
  if [ -n "$SI" ] && [ "${SIMCTL_CHILD_CC_QUICK:-0}" != 1 ]; then
    sudo "$SI" dump-concurrency $APID >> $W/raw/concurrency.txt 2>&1
  fi
  vmmap $APID 2>/dev/null | grep '^__TEXT ' | grep -F -e libGPTCompat16 "${image_names[@]}" > $W/raw/images.txt
fi
DATA=$(xcrun simctl get_app_container $UDID "$BUNDLE_ID" data 2>/dev/null)
cp "$DATA/Documents/GPTCompat16_missing.log" $R/ 2>/dev/null
if [ "${SIMCTL_CHILD_CC_VIEWDEBUG:-0}" = 1 ]; then cp "$DATA/tmp/viewdebug.json" "$R/" 2>/dev/null; fi
cp "$DATA"/tmp/unimplemented_sels.txt $R/ 2>/dev/null
for f in "$DATA"/tmp/cc_out/*.{txt,tsv,log,json,png}; do
  [[ -f "$f" && ! -L "$f" ]] && cp "$f" "$R/"
done
cp "$DATA"/Documents/GPTCompat16*.log $R/ 2>/dev/null
SUI="$SIM_ROOT/System/Library/Frameworks/SwiftUI.framework/SwiftUI"
[ -f "$SUI" ] || SUI=
[ -n "$SUI" ] && nm -gU "$SUI" 2>/dev/null | grep -iE 'viewdebug|ViewDebug' | head -100 > $R/swiftui_viewdebug_syms.txt
if [ -n "$SUI" ] && [ "${SIMCTL_CHILD_CC_LAUNCH_ONLY:-0}" != 1 ]; then  # symbolize SwiftUI frames of the [obsbt] backtraces
  grep -ohE 'SwiftUI\+0x[0-9a-f]+' $W/raw/stderr.txt | sort -u | sed 's/SwiftUI+//' > $R/sui_offs.txt
  [[ "$SIM_VERSION" == 16.4 ]] && printf '%s\n' 0x5691a4 0x527b74 0xbe13a0 0x527aa4 0xbe1964 0x383a00 >> $R/sui_offs.txt
  nm -n "$SUI" 2>/dev/null | grep -E '^[0-9a-f]+ [tT] ' > $W/raw/sui_nm.txt
  python3 - $R/sui_offs.txt $W/raw/sui_nm.txt > $R/obsbt_swiftui.txt <<'PY' || true
import sys, bisect, subprocess
offs = [int(l, 16) for l in open(sys.argv[1]) if l.strip()]
syms = [(int(a, 16), n) for a, _, n in (l.split(None, 2) for l in open(sys.argv[2]))]
addrs = [a for a, _ in syms]
names = []
for o in offs:
    i = bisect.bisect_right(addrs, o) - 1
    names.append((o, syms[i][1].strip() if i >= 0 else '?', o - addrs[i] if i >= 0 else 0))
dem = subprocess.run(['xcrun', 'swift-demangle', '--compact'], input='\n'.join(n.lstrip('_') if n.startswith('_$s') else n for _, n, _ in names), capture_output=True, text=True).stdout.split('\n')
for (o, n, d), dm in zip(names, dem): print(f'SwiftUI+{o:#x}\t+{d:#x}\t{dm[:300]}')
PY
  rm -f $W/raw/sui_nm.txt
fi
xcrun simctl spawn $UDID launchctl list 2>/dev/null | grep -Fi "$BUNDLE_ID" > $R/running.txt
# Early launch iterations can use process output and the crash report alone.
# Preserve all fixture checks, screenshots, stderr and fatal diagnostics.
if [ "${SIMCTL_CHILD_CC_LAUNCH_ONLY:-0}" = 1 ]; then
  : > "$W/raw/log.txt"
else
  xcrun simctl spawn $UDID log show --start "$(date -r $((START-5)) '+%Y-%m-%d %H:%M:%S')" --style compact \
    --predicate "process == \"$EXE\" OR (process == \"SpringBoard\" AND eventMessage CONTAINS[c] \"$BUNDLE_ID\")" > $W/raw/log.txt 2>&1
fi
python3 tools/sim_evidence.py "$W/raw" "$R" || exit 1
grep -E 'GPTCompat16|dyld|Symbol not found|Library not loaded|Termination|fault|crash' $R/log.txt | head -80 > $R/log_key.txt

for f in ~/Library/Logs/DiagnosticReports/"$EXE"*.ips; do [[ -f "$f" && "$f" -nt "$W/raw/launch-start" ]] && python3 tools/ips_summary.py "$f" >> $R/crash_summary.txt; done
if [ -f "$R/crash_summary.txt" ]; then
  nm -an build/iphonesimulator/libGPTCompat16.dylib > "$W/raw/shim_nm.txt"
  python3 - "$R/crash_summary.txt" "$W/raw/shim_nm.txt" > "$R/shim_frames.txt" <<'PY'
import bisect, re, sys
offs = sorted({int(x, 16) for x in re.findall(r"libGPTCompat16\.dylib\s*\+0x([\da-f]+)",open(sys.argv[1]).read())})
syms = sorted((int(x[0],16),x[2]) for x in (line.split(None,2) for line in open(sys.argv[2])) if len(x)==3 and re.fullmatch(r'[\da-f]+',x[0]))
for off in offs:
    pos = bisect.bisect_right(syms,(off,chr(0x10ffff))) - 1
    if pos >= 0: print(f"shim+{off:#x} {syms[pos][1].strip()} +{off-syms[pos][0]:#x}")
PY
fi
if [ -f "$R/objc_gap.txt" ]; then python3 tools/objc_gap.py verify "$APP_DATA/objc_candidates.tsv" "$R" > "$R/objc_verify.txt" 2>&1 || echo "inventory gaps detected"; fi
if [ -f "$R/objc_protocols.tsv" ]; then
  python3 tools/objc_gap.py unmatched "$APP_DATA/objc_app_objc.tsv" "$R" > "$R/objc_unmatched.txt" || exit 1
fi
if [ -f "$R/crawl.log" ]; then python3 tools/crawl_report.py "$R" > "$R/crawl.md"; fi
echo "== summary"; cat $R/install.txt $R/launch.txt $R/running.txt $R/GPTCompat16_missing.log 2>/dev/null
cat $R/crash_summary.txt 2>/dev/null | head -60; head -40 $R/log_key.txt
python3 tools/sim_report.py "$R" || exit 1
if [[ "$APP" == claude ]]; then grep -qF "offline Foundation fixture active" "$R/stderr.txt" || exit 1; fi
# Preserve diagnostics even when the cycle itself failed or never ran.
exit "$cycle_status"
)

if [[ "$APP" == claude && "${EXTRA_ENV:-}" == CC_CLAUDE_RUNS=1 ]]; then
  # Stop on the first failure so a prior crash cannot pollute another case.
  CC_TAPS=none
  CLAUDE_CASE=welcome WAIT=63 CC_DUMP_AT=51 EXTRA_ENV="CC_BARE=1 CC_QUICK=1 CC_LAUNCH_ONLY=1" run_app || exit 1
  CLAUDE_CASE=cycle WAIT=79 CC_DUMP_AT=62 EXTRA_ENV="CC_QUICK=1 CC_SCENE_CYCLE=1 CC_SELFTEST=scene" run_app || exit 1
  grep -Eq 'DONE claudechat pass=[1-9][0-9]* fail=0$' work/result/cycle/selftest_claudechat.txt || exit 1
  CLAUDE_CASE=bare WAIT=60 CC_DUMP_AT=54 EXTRA_ENV="CC_BARE=1 CC_QUICK=1" run_app
elif [[ " ${EXTRA_ENV:-} " =~ " CC_APP_GROUPS="([a-z,]+)" " ]]; then
  if [[ " $EXTRA_ENV " == *" CC_SIM_OFFLINE=1 "* ]]; then
    export SIMCTL_CHILD_CC_SIM_OFFLINE=1
  fi
  source tools/os16_apps.sh "${BASH_REMATCH[1]}"
elif [[ " ${EXTRA_ENV:-} " == *" CC_SPACE_OFFLINE=1 "* ]]; then
  # Use the same installed runtime and libraries, but separate devices and
  # results. Preserve either failure and collect the other suite as well.
  status=0
  run_app || status=1
  if [[ " ${EXTRA_ENV:-} " == *" CC_LIBPAGE=1 "* ]]; then
    HOST_GROUP=libpage WAIT=220 EXTRA_ENV='CC_TEST_HOST=1 CC_SELFTEST=libpage,margins,tabdescriptor,space16' \
      bash tools/test_host.sh || status=1
    exit "$status"
  fi
  HOST_GROUP=space WAIT=230 \
    EXTRA_ENV='CC_TEST_HOST=1 CC_SELFTEST=search16,tabs,style16,repr16,library16,spacegraph,spacecontrol,spaceremount,spacepath,spacemenu,spaceshelf,spacefield,space16,spacenative,tabstyle,tabstylesys' \
    bash tools/test_host.sh || status=1
  exit "$status"
else
  run_app
fi
