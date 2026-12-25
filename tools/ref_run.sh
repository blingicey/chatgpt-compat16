#!/bin/bash
# Reference run: the ORIGINAL, unpatched app (release asset "orig" of the private assets repo) on an iOS 18.x
# simulator, with no compat libraries. Only the automation dylib built from shim/SimRoute.{m,swift}
# (+ shim/KeychainCompat.c, see below) is injected with DYLD_INSERT_LIBRARIES, so that the same script
# (CC_ROUTE_SCRIPT) can be replayed against the iOS 16.4 compat build (tools/sim_run.sh) and compared:
# launch timeline, RootViewModel state changes, thrown errors, URL tasks, screenshots.
#   REF_IOS=18            runtime version prefix (newest installed match wins)
#   REF_SCRIPT=...        CC_ROUTE_SCRIPT for the app      REF_TL=0.5,40   in-app timeline screenshots
#   REF_WAIT=70           seconds to let the app run       EXTRA_ENV='K=V K2=V2'  extra env for the app
# Needs GH_TOKEN/ASSETS_TOKEN (read access to the assets repo). Collects text + PNG only into work/result.
set -uo pipefail
cd "$(dirname "$0")/.."
W=work; R=$W/result; rm -rf $W; mkdir -p $R
B=build/ref; mkdir -p $B

echo '== automation dylib'
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
T=arm64-apple-ios17.0-simulator
xcrun clang -target $T -isysroot "$SDK" -fno-objc-arc -fmodules -O1 -DCC_REF=1 -c shim/SimRoute.m -o $B/SimRoute_m.o || exit 1
# The simulator build is not entitled to the app's keychain access groups (SecItem* -> errSecMissingEntitlement):
# same remedy as in the compat layer, so both runs see a working keychain.
xcrun clang -target $T -isysroot "$SDK" -O1 -DCC_REF=1 -c shim/KeychainCompat.c -o $B/KeychainCompat.o || exit 1
xcrun swiftc -target $T -sdk "$SDK" -parse-as-library -O -swift-version 5 -module-name RefAuto -D CC_REF \
  -emit-library -o $B/libRefAuto.dylib shim/SimRoute.swift $B/SimRoute_m.o $B/KeychainCompat.o \
  -framework UIKit -framework Security -framework AuthenticationServices \
  -Xlinker -install_name -Xlinker @rpath/libRefAuto.dylib 2>&1 | grep -v 'warning:' | head -40
[ -f $B/libRefAuto.dylib ] || { echo 'automation dylib did not build'; exit 1; }
[ "${REF_BUILD_ONLY:-0}" = 1 ] && exit 0

echo '== simulator runtime'
xcrun simctl list runtimes | tee $R/runtimes.txt
IFS='|' read -r RT_ID RT_ROOT RT_VER DEVTYPE < <(xcrun simctl list runtimes -j | python3 -c '
import json, os, sys
want = os.environ.get("REF_IOS", "18")
rts = [r for r in json.load(sys.stdin)["runtimes"] if r.get("platform") == "iOS" and r.get("isAvailable") and (r["version"] == want or r["version"].startswith(want + "."))]
if not rts: sys.exit(0)
r = max(rts, key=lambda r: tuple(int(x) for x in r["version"].split(".")))
names = [d["name"] for d in r.get("supportedDeviceTypes", [])]
dev = next((n for n in ("iPhone 16", "iPhone 15", "iPhone 14") if n in names), next((n for n in names if n.startswith("iPhone")), "iPhone 14"))
print("|".join([r["identifier"], r["runtimeRoot"], r["version"], dev]))
')
[ -n "${RT_ID:-}" ] || { echo "no iOS ${REF_IOS:-18}.x simulator runtime installed"; exit 1; }
echo "runtime $RT_ID ($RT_VER) root=$RT_ROOT device=$DEVTYPE" | tee $R/runtime.txt

echo '== app'
GH_TOKEN="${ASSETS_TOKEN:-${GH_TOKEN:-}}" gh release download orig -R "${ASSETS_REPO:-blingicey/chatgpt-compat16-assets}" \
  -p orig.ipa -D $W || { echo "cannot fetch orig.ipa (ASSETS_TOKEN secret missing?)"; exit 1; }
unzip -q $W/orig.ipa -d $W/x
APP=$W/x/Payload/ChatGPT.app
rm -rf "$APP/PlugIns" "$APP/Extensions" "$APP/Watch"
for p in "$APP/Info.plist" "$APP"/Frameworks/*.framework/Info.plist; do
  plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$p" 2>/dev/null
  plutil -replace DTPlatformName -string iphonesimulator "$p" 2>/dev/null
done
find "$APP" -type f | while read -r f; do python3 tools/replatform.py "$f"; done > $R/replatform.txt
python3 tools/route_preview.py "$APP/ChatGPT" "$APP/Frameworks/ChatGPT.framework/ChatGPT" > "$R/ui_entrypoints.txt"
python3 tools/route_refprep.py "$APP" "$RT_ROOT" | tee $R/refprep.txt
cp $B/libRefAuto.dylib "$APP/Frameworks/"
find "$APP/Frameworks" -name '*.dylib' -exec codesign -f -s - {} \; 2>&1 | tail -3
for fw in "$APP"/Frameworks/*.framework; do codesign -f -s - "$fw" 2>&1 | tail -1; done
cat > $W/sim_ent.plist <<'EOT'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.application-groups</key><array><string>group.com.openai.chat</string></array>
</dict></plist>
EOT
codesign -f -s - --entitlements $W/sim_ent.plist "$APP" 2>&1 | tail -2

echo '== run'
UDID=$(xcrun simctl create ref18 "$DEVTYPE" "$RT_ID") || exit 1
xcrun simctl boot $UDID; xcrun simctl bootstatus $UDID -b > /dev/null
xcrun simctl install $UDID "$APP" 2>&1 | tee $R/install.txt
APPDIR=$(xcrun simctl get_app_container $UDID com.openai.chat app)
for kv in ${EXTRA_ENV:-}; do export "SIMCTL_CHILD_$kv"; done
export SIMCTL_CHILD_DYLD_INSERT_LIBRARIES="$APPDIR/Frameworks/libRefAuto.dylib"
export SIMCTL_CHILD_CC_ROUTE=1 SIMCTL_CHILD_CC_ROUTE_SCRIPT="${REF_SCRIPT:-}" SIMCTL_CHILD_CC_ROUTE_TL="${REF_TL:-}"
mkdir -p "$W/raw"
START=$(date +%s)
xcrun simctl launch --stdout=$PWD/$W/raw/stdout.txt --stderr=$PWD/$W/raw/stderr.txt $UDID com.openai.chat 2>&1 | tee $R/launch.txt
WAIT=${REF_WAIT:-70}
for ((t = 5; t <= WAIT; t += 5)); do
  sleep 5; xcrun simctl io $UDID screenshot $R/shot_$(printf %03d $t).png > /dev/null 2>&1
done
APID=$(pgrep -f 'ChatGPT.app/ChatGPT$' | head -1)
if [ -n "$APID" ]; then
  sample $APID 1 -file $W/raw/sample.txt > /dev/null 2>&1
  vmmap $APID 2>/dev/null | grep -E '^__TEXT .*(ChatGPT|OpenAIXPlat|libRefAuto)' > $W/raw/images.txt
fi
DATA=$(xcrun simctl get_app_container $UDID com.openai.chat data 2>/dev/null)
cp -R "$DATA"/tmp/cc_out/. $R/ 2>/dev/null
xcrun simctl spawn $UDID launchctl list 2>/dev/null | grep -i openai > $R/running.txt
xcrun simctl spawn $UDID log show --start "$(date -r $((START-5)) '+%Y-%m-%d %H:%M:%S')" --style compact \
  --predicate 'process == "ChatGPT"' > $W/raw/log.txt 2>&1
python3 tools/sim_evidence.py "$W/raw" "$R" || exit 1
grep -E 'dyld|Symbol not found|Library not loaded|Termination|fault|crash|keychain\]' $R/log.txt | head -80 > $R/log_key.txt

for f in ~/Library/Logs/DiagnosticReports/ChatGPT*.ips; do [ -f "$f" ] && python3 tools/ips_summary.py "$f" >> $R/crash_summary.txt; done
echo "== summary"; cat $R/install.txt $R/launch.txt $R/running.txt 2>/dev/null
cat $R/crash_summary.txt 2>/dev/null | head -60; head -30 $R/log_key.txt
echo "== route"; grep -vE '^\[ *[0-9.]+\] \[(net|labels)\]' $R/route.txt 2>/dev/null | cut -c1-400 | head -150
true
