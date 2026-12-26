#!/bin/bash
# Run after simctl bootstatus -b. Capture the actual device's runtime, even
# if this script was called without an exported SIM_RUNTIME variable.
set -euo pipefail
udid=${1:?simulator UDID}
output=${2:?libsystem.tsv output}
tmp=$(mktemp -d)
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun clang -target arm64-apple-ios16.0-simulator -isysroot "$sdk" -O1 \
  tools/os16_device_probe.c -o "$tmp/probe"
xcrun simctl list -j | python3 -c '
import json, sys
data = json.load(sys.stdin)
key, = (k for k, devices in data["devices"].items()
        if any(d["udid"] == sys.argv[1] and d["state"] == "Booted" for d in devices))
rt, = (r for r in data["runtimes"] if r["identifier"] == key)
print("libSystem.B", rt["version"], rt["buildversion"], sep="\t")
' "$udid" > "$tmp/header"
xcrun simctl spawn "$udid" "$tmp/probe" "$PWD/tools/os16_libsystem.txt" "$tmp/rows"
tail -1 "$tmp/rows" | grep -qx DONE
cat "$tmp/header" "$tmp/rows" > "$output"
head -1 "$output"
awk -F '\t' 'NF==5 {n++; ok+=$2; wide+=$4} END {print "dlsym FIRST", ok, "scope", wide, "of", n}' "$output"
