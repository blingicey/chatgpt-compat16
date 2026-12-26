#!/bin/bash
# Run before launching the app. This command never fetches or embeds an app.
set -euo pipefail
udid=$1
fixture=$2
result=$3
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
probe="$(dirname "$fixture")/probe"
xcrun clang -target arm64-apple-ios16.0-simulator -isysroot "$sdk" \
  -Wl,-rpath,@executable_path/CompatFixture.app/Frameworks -Wl,-rpath,/usr/lib/swift \
  tools/library_abort.c -o "$probe"
xcrun simctl spawn "$udid" "$probe" "$fixture/Frameworks/libGPTCompat16.dylib" > "$result/abort16.txt"
grep -Fx 'PASS __libcpp_verbose_abort SIGABRT' "$result/abort16.txt"
