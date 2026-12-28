#!/bin/bash
# usage: run.sh <source.swift> — builds one file against the iOS 18 SDK and runs it on the preinstalled iOS 18 simulator.
set -euo pipefail
src=$1; name=$(basename "$src" .swift); out=work/$name.app; mkdir -p "$out" work/result
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -parse-as-library -swift-version 5 -O -target arm64-apple-ios18.0-simulator -sdk "$sdk" "$src" -o "$out/$name"
cat > "$out/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>$name</string><key>CFBundleIdentifier</key><string>org.compat16.native</string><key>CFBundleName</key><string>$name</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleVersion</key><string>1</string><key>CFBundleShortVersionString</key><string>1</string><key>MinimumOSVersion</key><string>18.0</string><key>UILaunchScreen</key><dict/></dict></plist>
P
codesign -s - "$out"
xcrun vtool -show-build "$out/$name" | tee "work/result/$name.build.txt"
udid=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]; best=sorted((k,v) for k,v in d.items() if "iOS-18" in k and v)[-1]
print(next(x["udid"] for x in best[1] if x["name"].startswith("iPhone")))')
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl install "$udid" "$out"
xcrun simctl launch --terminate-running-process --console-pty "$udid" org.compat16.native > "work/result/$name.txt" 2>&1 & pid=$!
for ((i=0; i<150; i++)); do grep -q "ALL DONE" "work/result/$name.txt" 2>/dev/null && break; kill -0 $pid 2>/dev/null || break; sleep 1; done
xcrun simctl terminate "$udid" org.compat16.native || true; wait $pid || true
grep -c "\[native\]" "work/result/$name.txt"; grep -q "ALL DONE" "work/result/$name.txt"
