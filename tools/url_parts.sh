#!/bin/bash
# Ask the booted simulator's Foundation for the six URL parts that iOS 16
# exposes as percentEncoded getters, one process per call, and compare
# libGPTCompat16's replacement when the library exports it. Local parsing only.
# usage: url_parts.sh <udid> <fixture.app> <result dir>
set -uo pipefail
udid=$1
fixture=$2
result=$3
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
# A stuck call must not hold the runner. perl is on every macOS image.
limited() { perl -e 'alarm shift; exec @ARGV or exit 127' 30 "$@"; }
probe="$(dirname "$fixture")/url_probe"
lib="$fixture/Frameworks/libGPTCompat16.dylib"
xcrun swiftc -target arm64-apple-ios16.0-simulator -sdk "$sdk" -O \
  -Xlinker -rpath -Xlinker @executable_path/CompatFixture.app/Frameworks \
  -Xlinker -rpath -Xlinker /usr/lib/swift tools/url_parts.swift -o "$probe" || exit 1
codesign --force --sign - "$probe" >/dev/null 2>&1 || true
count=$(xcrun simctl spawn "$udid" "$probe" count) || { echo "url probe did not start" >&2; exit 1; }
compat=1
nm -gU "$lib" 2>/dev/null | grep -q ' _cc16_url_part$' || compat=0
if (( compat )); then
  # One recorded call shows a loader error before 216 calls repeat it.
  limited xcrun simctl spawn "$udid" "$probe" compat "$lib" 0 2 1 > "$result/url_compat_first.txt" 2>&1
  echo "rc=$?" >> "$result/url_compat_first.txt"
fi
out="$result/url_parts.tsv"
printf 'case\tgetter\tencoded\tsystem\tcompat\n' > "$out"
mismatch=0 traps=0 calls=0
names=(user password host path query fragment)
for ((i = 0; i < count; i++)); do
  for g in 0 1 2 3 4 5; do
    for e in 1 0; do
      calls=$((calls + 1))
      sys=$(limited xcrun simctl spawn "$udid" "$probe" system "$i" "$g" "$e" 2>/dev/null)
      rc=$?
      if (( rc != 0 )) || [[ -z "$sys" ]]; then sys="TRAP rc=$rc"; traps=$((traps + 1)); fi
      cmp=-
      if (( compat )); then
        cmp=$(limited xcrun simctl spawn "$udid" "$probe" compat "$lib" "$i" "$g" "$e" 2>/dev/null) || cmp="TRAP rc=$?"
        if [[ "$sys" == TRAP* ]]; then
          # Newer systems answer nil for a missing part, and "" for a missing path.
          want=NIL; (( g == 3 )) && want=$'VALUE\t'
          [[ "$cmp" == "$want" ]] || mismatch=$((mismatch + 1))
        elif [[ "$cmp" != "$sys" ]]; then
          mismatch=$((mismatch + 1))
        fi
      fi
      printf '%s\t%s\t%s\t%s\t%s\n' "$i" "${names[$g]}" "$e" "${sys//$'\t'/=}" "${cmp//$'\t'/=}" >> "$out"
    done
  done
done
summary="URL parts calls=$calls system_traps=$traps compat=$compat mismatches=$mismatch"
echo "$summary" | tee "$result/url_parts.txt"
(( compat == 0 || mismatch == 0 ))
