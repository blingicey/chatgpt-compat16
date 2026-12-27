#!/bin/bash
# A fresh native client per call. Send only indices and outcome categories to
# the report. Distinguish SIGTRAP in a getter from an unrelated failure.
set -euo pipefail
udid=$1
fixture=$2
result=$3
probe="$(dirname "$fixture")/url_probe"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun swiftc -target arm64-apple-ios16.0-simulator -sdk "$sdk" -O \
  -Xlinker -rpath -Xlinker @executable_path/CompatFixture.app/Frameworks \
  -Xlinker -rpath -Xlinker /usr/lib/swift tools/claude_url_probe.swift -o "$probe"
codesign --force --sign - "$probe"
otool -L "$probe" > "$probe.links"
if grep -q GPTCompat "$probe.links"; then echo "Bound native client"; exit 1; fi
nm -um "$probe" | grep 'Foundation3URLV.*14percentEncoded' > "$result/url_imports.txt"
[[ $(wc -l < "$result/url_imports.txt") -eq 6 ]]
run() { perl -e 'alarm shift; exec @ARGV or exit 127' "$1" xcrun simctl spawn "$udid" "$probe" "${@:2}" 2>/dev/null; }
run 120 compat "$fixture/Frameworks/libGPTCompat16.dylib" > "$probe.compat"
[[ $(wc -l < "$probe.compat") -eq 144 ]]
out="$result/url_pairs.tsv"
printf 'case\tgetter\tencoded\tsystem\tcompat\tstatus\n' > "$out"
names=(user password host path query fragment)
calls=0 traps=0 failures=0
while read -r i g e compat; do
  rc=0
  # Bound the complete simctl launch, including runner contention.
  answer=$(run 90 "$i" "$g" "$e" </dev/null) || rc=$?
  status=FAIL
  sys=error-$rc
  if [[ "$rc" == 133 && "$answer" == ready ]]; then
    sys=SIGTRAP
    traps=$((traps+1))
    if [[ "$g" == 3 && "$compat" == empty || "$g" != 3 && "$compat" == nil ]]; then status=fallback; fi
  elif [[ "$rc" == 0 && "$answer" == ready$'\n'* ]]; then
    sys=${answer#*$'\n'}
    if [[ ! "$sys" =~ ^(nil|empty|v[0-9]+)$ ]]; then sys=unknown; fi
    if [[ "$sys" != unknown && "$sys" == "$compat" ]]; then status=match; fi
  fi
  if [[ "$i" == 0 && ( "$status" != match || "$sys" == nil || "$sys" == empty ) ]]; then status=FAIL; fi
  if [[ "$status" == FAIL ]]; then failures=$((failures+1)); fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$i" "${names[$g]}" "$e" "$sys" "$compat" "$status" >> "$out"
  calls=$((calls+1))
done < "$probe.compat"
echo "URL calls=$calls system_traps=$traps failures=$failures" | tee "$result/url_summary.txt"
(( calls == 144 && failures == 0 ))
