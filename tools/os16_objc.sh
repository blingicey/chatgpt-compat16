#!/bin/bash
# Isolated system probe. No app, shim, or test host is loaded.
set -euo pipefail
runtime=${1:?simulator runtime identifier}
out=${2:?output directory}
mkdir -p "$out"
tmp=$(mktemp -d)
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
target=arm64-apple-ios16.0-simulator
xcrun clang -target "$target" -isysroot "$sdk" -fmodules -O1 -c tools/os16_objc.m -o "$tmp/probe.o"
xcrun swiftc -target "$target" -sdk "$sdk" -swift-version 5 -parse-as-library -emit-executable \
    tools/os16_objc.swift "$tmp/probe.o" -o "$tmp/probe" -framework Foundation -framework UIKit -framework SwiftUI
python3 - > "$tmp/symbols" <<'PY'
import pathlib, re
symbols = set()
for name in ('vendor/Observation/obs_support.c', 'shim/CompatObjC.m', 'shim/G_ButtonBorder.c',
             'shim/ObsDyn.swift', 'shim/Private16.m', 'shim/ObjC17.m', 'shim/Scroll.swift'):
    text = pathlib.Path(name).read_text(encoding='utf-8')
    symbols.update(re.findall(r'(?:dlsym\(RTLD_DEFAULT,\s*|@_silgen_name\()"((?:AG|\$s7SwiftUI|swift_)[^"]+)"', text))
print(*sorted(symbols), sep='\n')
PY
udid=$(xcrun simctl create "objc-$runtime" "iPhone 13" "$runtime")
trap 'xcrun simctl shutdown "$udid" || true' EXIT
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b > /dev/null
bash tools/os16_device_probe.sh "$udid" "$out/libsystem.tsv"
xcrun simctl spawn "$udid" "$tmp/probe" "$tmp/symbols" "$tmp/objc.tsv"
tail -1 "$tmp/objc.tsv" | grep -x DONE
gzip -c "$tmp/objc.tsv" > "$out/objc.tsv.gz"
