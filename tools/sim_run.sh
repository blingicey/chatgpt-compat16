#!/bin/bash
# Patch the decrypted IPA (release asset "orig"), retarget it to the iOS Simulator, run it on an
# iOS 16.4 simulator and collect: stdout/stderr, unified log, crash reports, missing-API log, screenshot.
# Needs: build/iphonesimulator/*.dylib (PLATFORM=iphonesimulator tools/build.sh), iOS 16.4 runtime, GH_TOKEN.
set -uo pipefail
cd "$(dirname "$0")/.."
if [[ " ${EXTRA_ENV:-} " == *" CC_TEST_HOST=1 "* ]]; then
  exec bash tools/test_host.sh
fi
W=work; R=$W/result; rm -rf $W; mkdir -p $R
# test input lives in a private repo (this repo is public); ASSETS_TOKEN = read-only token for it
GH_TOKEN="${ASSETS_TOKEN:-${GH_TOKEN:-}}" gh release download orig -R "${ASSETS_REPO:-blingicey/chatgpt-compat16-assets}" \
  -p orig.ipa -D $W || { echo "cannot fetch orig.ipa (ASSETS_TOKEN secret missing?)"; exit 1; }
unzip -q $W/orig.ipa -d $W/x
APP=$W/x/Payload/ChatGPT.app
rm -rf "$APP/PlugIns" "$APP/Extensions"
if [[ " ${EXTRA_ENV:-} " == *" CC_ROUTE=1 "* ]]; then
  python3 tools/abi_context.py "$APP/Frameworks/ChatGPT.framework/ChatGPT" > "$R/abi_context.txt"
  python3 tools/route_preview.py "$APP/ChatGPT" "$APP/Frameworks/ChatGPT.framework/ChatGPT" > "$R/ui_entrypoints.txt"
fi
if [[ " ${EXTRA_ENV:-} " == *" CC_OBJC_PROTOCOLS=1 "* ]]; then
  python3 tools/objc_ui.py "$APP/Frameworks/ChatGPT.framework/ChatGPT" "$APP/Frameworks/OpenAIXPlat.framework/OpenAIXPlat" > "$R/objc_ui.txt" || exit 1
fi
# diagnostics: how the custom symbol that draws only a corner on iOS 16 is stored (asset metadata only)
CAR="$APP/Frameworks/ChatGPT.framework/Assets_Assets.bundle/Assets.car"
[ -f "$CAR" ] && xcrun assetutil --info "$CAR" 2>/dev/null | python3 -c '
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
  cp "$W/glyph_names.txt" "$APP/cc_glyph_names.txt"
fi
codesign -d --entitlements :- "$APP/ChatGPT" > $W/ent.plist 2>/dev/null || true
# simulator: drop entitlements that need provisioning
/usr/libexec/PlistBuddy -c 'Print' $W/ent.plist > /dev/null 2>&1 || echo '<plist version="1.0"><dict/></plist>' > $W/ent.plist

case " ${EXTRA_ENV:-} " in
  *" CC_SURVEY=1 "*)
    python3 tools/assoc_context.py "$APP/Frameworks/ChatGPT.framework/ChatGPT" > "$R/assoc_context.txt" || echo "associated type inventory unavailable"
    # Classify against the original bind flags, before patching makes imports weak.
    python3 tools/macho_scan.py "$APP" > "$W/import-summary.txt" || exit 1
    mkdir -p "$W/imports"
    find "$APP" -name '*.imports.txt' | while read -r file; do
      mv "$file" "$W/imports/$(basename "$(dirname "$file")").imports.txt"
    done ;;
esac

for kv in MAIN:ChatGPT CGF:Frameworks/ChatGPT.framework/ChatGPT XPLAT:Frameworks/OpenAIXPlat.framework/OpenAIXPlat \
          EXP:Frameworks/ExperianIDVerifySDK.framework/ExperianIDVerifySDK \
          FIN:Frameworks/ChatGPTFinanceExperianImplementation.framework/ChatGPTFinanceExperianImplementation; do
  k=${kv%%:*}; f="$APP/${kv#*:}"
  python3 tools/patch_bin.py "$f" "$f.p" data/genuine_$k.tsv data/relocated_$k.tsv | tail -2 && mv "$f.p" "$f"
done
cp build/iphonesimulator/libGPTCompat16.dylib build/iphonesimulator/libswiftObservation.dylib \
   build/iphonesimulator/libswiftSynchronization.dylib "$APP/Frameworks/"
for p in "$APP/Info.plist" "$APP"/Frameworks/*.framework/Info.plist; do
  plutil -replace MinimumOSVersion -string 16.0 "$p" 2>/dev/null
  plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$p" 2>/dev/null
  plutil -replace DTPlatformName -string iphonesimulator "$p" 2>/dev/null
done
find "$APP" -type f | while read -r f; do python3 tools/replatform.py "$f"; done > $R/replatform.txt
find "$APP/Frameworks" -name '*.dylib' -exec codesign -f -s - {} \; 2>&1 | tail -3
for fw in "$APP"/Frameworks/*.framework; do codesign -f -s - "$fw" 2>&1 | tail -1; done
# keep only the app-group entitlement: the app keeps shared state in group.com.openai.chat
cat > $W/sim_ent.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.application-groups</key><array><string>group.com.openai.chat</string></array>
</dict></plist>
EOF
/usr/libexec/PlistBuddy -c 'Print' $W/ent.plist > /dev/null 2>&1
# the simulator does not check provisioning: sign with the app's own entitlements (keychain groups etc.)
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
codesign -f -s - --entitlements $W/sim_ent.plist "$APP" 2>&1 | tail -2
codesign -d --entitlements :- "$APP" > /dev/null 2>&1

UDID=$(xcrun simctl create t16 "iPhone 14" com.apple.CoreSimulator.SimRuntime.iOS-16-4)
xcrun simctl boot $UDID; xcrun simctl bootstatus $UDID -b > /dev/null
xcrun simctl install $UDID "$APP" 2>&1 | tee $R/install.txt
for kv in ${EXTRA_ENV:-}; do export "SIMCTL_CHILD_$kv"; done   # extra switches for the app (sim.yml input "extra")
if [ "${SIMCTL_CHILD_CC_SURVEY:-0}" = 1 ]; then
  exec bash tools/survey_run.sh "$UDID" "$R"
fi
mkdir -p "$W/raw"
START=$(date +%s)
# extra "CC_BARE=1": start the app the way a device does. No SwiftUI view-debug mode, no accessibility
# automation, no scripted tap, no UI dump.
if [ "${SIMCTL_CHILD_CC_BARE:-0}" = 1 ]; then
  CC_TAPS=; CC_DUMP_AT=100000
else
  export SIMCTL_CHILD_SWIFTUI_VIEW_DEBUG=${VIEW_DEBUG:-27}
fi
SIMCTL_CHILD_CC_TAPS="${CC_TAPS:-}" SIMCTL_CHILD_CC_DUMP_AT="${CC_DUMP_AT:-15}" SIMCTL_CHILD_CC_FAKE_DC="${CC_FAKE_DC:-0}" \
  xcrun simctl launch --stdout=$PWD/$W/raw/stdout.txt --stderr=$PWD/$W/raw/stderr.txt $UDID com.openai.chat 2>&1 | tee $R/launch.txt
for ((t = 10; t < ${WAIT:-45}; t += 10)); do   # timeline screenshots
  sleep 10
  if [[ "${SIMCTL_CHILD_CC_SCENE_CYCLE:-0}" == 1 && "$t" == 20 ]]; then
    # Keep the old process and its log descriptors. A new process is a failure.
    pid_before=$(pgrep -f 'ChatGPT.app/ChatGPT$' | head -1)
    xcrun simctl launch "$UDID" com.apple.Preferences >/dev/null || exit 1
    sleep 4
    xcrun simctl launch "$UDID" com.openai.chat >/dev/null || exit 1
    pid_after=$(pgrep -f 'ChatGPT.app/ChatGPT$' | head -1)
    [[ -n "$pid_before" && "$pid_before" == "$pid_after" ]] || exit 1
  fi
  if ! pgrep -f 'ChatGPT.app/ChatGPT$' >/dev/null; then break; fi
  xcrun simctl io $UDID screenshot $R/shot_$(printf %02d $t).png > /dev/null 2>&1
done
if (( t >= ${WAIT:-45} )); then sleep $(( ${WAIT:-45} - t + 10 )); fi
xcrun simctl io $UDID screenshot $R/screen.png > /dev/null 2>&1
APID=$(pgrep -f 'ChatGPT.app/ChatGPT$' | head -1)
if [ -n "$APID" ]; then  # where is the app waiting? thread stacks + Swift task tree
  sample $APID 2 -file $W/raw/sample.txt > /dev/null 2>&1
  SI=$(xcrun --find swift-inspect 2>/dev/null); echo "swift-inspect: ${SI:-none}" > $W/raw/concurrency.txt
  if [ -n "$SI" ] && [ "${SIMCTL_CHILD_CC_QUICK:-0}" != 1 ]; then
    sudo "$SI" dump-concurrency $APID >> $W/raw/concurrency.txt 2>&1
  fi
  vmmap $APID 2>/dev/null | grep -E '^__TEXT .*(ChatGPT|OpenAIXPlat|libGPTCompat16)' > $W/raw/images.txt
fi
DATA=$(xcrun simctl get_app_container $UDID com.openai.chat data 2>/dev/null)
cp "$DATA/Documents/GPTCompat16_missing.log" $R/ 2>/dev/null
if [ "${SIMCTL_CHILD_CC_VIEWDEBUG:-0}" = 1 ]; then cp "$DATA/tmp/viewdebug.json" "$R/" 2>/dev/null; fi
cp "$DATA"/tmp/logo_*.png $R/ 2>/dev/null
cp "$DATA"/tmp/unimplemented_sels.txt $R/ 2>/dev/null
cp -R "$DATA"/tmp/cc_out/. $R/ 2>/dev/null   # convention: text/PNG diagnostics the app writes to <tmp>/cc_out/ are collected (never binaries)
cp "$DATA"/Documents/GPTCompat16*.log $R/ 2>/dev/null
SUI=$(ls -d /Library/Developer/CoreSimulator/Volumes/iOS_*/Library/Developer/CoreSimulator/Profiles/Runtimes/iOS\ 16.4.simruntime/Contents/Resources/RuntimeRoot/System/Library/Frameworks/SwiftUI.framework/SwiftUI 2>/dev/null | head -1)
[ -n "$SUI" ] && nm -gU "$SUI" 2>/dev/null | grep -iE 'viewdebug|ViewDebug' | head -100 > $R/swiftui_viewdebug_syms.txt
if [ -n "$SUI" ]; then  # symbolize SwiftUI frames of the [obsbt] backtraces (sim SwiftUI keeps local symbols)
  grep -ohE 'SwiftUI\+0x[0-9a-f]+' $W/raw/stderr.txt | sort -u | sed 's/SwiftUI+//' > $R/sui_offs.txt
  printf '%s\n' 0x5691a4 0x527b74 0xbe13a0 0x527aa4 0xbe1964 0x383a00 >> $R/sui_offs.txt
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
xcrun simctl spawn $UDID launchctl list 2>/dev/null | grep -i openai > $R/running.txt
xcrun simctl spawn $UDID log show --start "$(date -r $((START-5)) '+%Y-%m-%d %H:%M:%S')" --style compact \
  --predicate 'process == "ChatGPT" OR (process == "SpringBoard" AND eventMessage CONTAINS[c] "openai")' > $W/raw/log.txt 2>&1
python3 tools/sim_evidence.py "$W/raw" "$R" || exit 1
grep -E 'GPTCompat16|dyld|Symbol not found|Library not loaded|Termination|fault|crash' $R/log.txt | head -80 > $R/log_key.txt

for f in ~/Library/Logs/DiagnosticReports/ChatGPT*.ips; do [ -f "$f" ] && python3 tools/ips_summary.py "$f" >> $R/crash_summary.txt; done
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
if [ -f "$R/objc_gap.txt" ]; then python3 tools/objc_gap.py verify data/objc_candidates.tsv "$R" > "$R/objc_verify.txt" 2>&1 || echo "inventory gaps detected"; fi
if [ -f "$R/objc_protocols.tsv" ]; then
  python3 tools/objc_gap.py unmatched data/objc_app_objc.tsv "$R" > "$R/objc_unmatched.txt" || exit 1
fi
if [ -f "$R/crawl.log" ]; then python3 tools/crawl_report.py "$R" > "$R/crawl.md"; fi
echo "== summary"; cat $R/install.txt $R/launch.txt $R/running.txt $R/GPTCompat16_missing.log 2>/dev/null
cat $R/crash_summary.txt 2>/dev/null | head -60; head -40 $R/log_key.txt
python3 tools/sim_report.py "$R"
