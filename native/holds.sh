#!/bin/bash
# The page of shim/T_HoldTap16.swift on the preinstalled iOS 18 simulator, driven by the same touches.
set -euo pipefail
cd "$(dirname "$0")/.."
app=$PWD/work/Holds.app R=$PWD/work/result; mkdir -p "$app" "$R"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -swift-version 5 -O -D CC_NATIVE -target arm64-apple-ios18.0-simulator -sdk "$sdk" -parse-as-library \
  shim/T_HoldTap16.swift native/Holds.swift -o "$app/Holds"
cat > "$app/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>Holds</string><key>CFBundleIdentifier</key><string>org.compat16.fixture</string><key>CFBundleName</key><string>Holds</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string><key>MinimumOSVersion</key><string>18.0</string><key>UILaunchScreen</key><dict/><key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict></dict></plist>
P
codesign -s - "$app"
xcrun vtool -show-build "$app/Holds"
runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json,sys
print(sorted((r["version"],r["identifier"]) for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["version"].startswith("18"))[-1][1])')
udid=$(xcrun simctl create holds "iPhone 14" "$runtime"); echo "$runtime" > "$R/runtime.txt"
xcrun simctl bootstatus "$udid" -b > /dev/null
xcrun simctl install "$udid" "$app"
xcrun simctl launch --stderr="$R/holds.txt" "$udid" org.compat16.fixture
sleep 4
rc=0; bash tools/focus_touch.sh "$udid" "$R" holdtap16 || rc=$?
sleep 2; cat "$R/holds.txt"; exit $rc
