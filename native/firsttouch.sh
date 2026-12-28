#!/bin/bash
# native/FirstTouch.swift on an iOS 16 simulator: launched again and again, each time touched by tools/ControlTouch.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
app=$PWD/work/FirstTouch.app R=$PWD/work/result; mkdir -p "$app" "$R"
source tools/sim_runtime.sh
ensure_sim_runtime | tail -1 | cut -d' ' -f1-3 | tee "$R/runtime.txt"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -swift-version 5 -O -target arm64-apple-ios16.0-simulator -sdk "$sdk" -parse-as-library \
  native/FirstTouch.swift -o "$app/FirstTouch"
otool -L "$app/FirstTouch" | tail -n +2 | awk '{print $1}' | tee "$R/links.txt"
if grep -vqE '^/(System/Library|usr/lib)/' "$R/links.txt"; then echo "not only system libraries"; exit 1; fi
cat > "$app/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>FirstTouch</string><key>CFBundleIdentifier</key><string>org.compat16.fixture</string><key>CFBundleName</key><string>FirstTouch</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string><key>MinimumOSVersion</key><string>16.0</string><key>UILaunchScreen</key><dict/><key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict></dict></plist>
P
codesign -s - "$app"
udid=$(xcrun simctl create first "iPhone 14" "$SIM_ID")
xcrun simctl bootstatus "$udid" -b > /dev/null
xcrun simctl install "$udid" "$app"
for n in $(seq -w 1 "${LAUNCHES:-14}"); do
  mkdir -p "$R/$n"
  xcrun simctl terminate "$udid" org.compat16.fixture > /dev/null 2>&1 || true
  xcrun simctl launch --stderr="$R/$n/stderr.txt" "$udid" org.compat16.fixture > /dev/null
  sleep 4
  bash tools/focus_touch.sh "$udid" "$R/$n" controltouch > /dev/null || true
  echo "$n $(tail -1 "$R/$n/touch.txt") | $(grep -E 'down|up|cancelled|tapped' "$R/$n/stderr.txt" | head -3 | cut -d' ' -f2- | tr '\n' ';')" | tee -a "$R/summary.txt"
done
