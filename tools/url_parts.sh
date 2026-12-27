#!/bin/bash
# Ask the booted simulator's Foundation for the six URL parts that iOS 16
# exposes as percentEncoded getters, one process per call, and compare
# libGPTCompat16 against the fixed expectations. Local parsing only.
# usage: url_parts.sh <udid> <fixture.app> <result dir> [paired|compat]
set -uo pipefail
udid=$1
fixture=$2
result=$3
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
# A stuck call must not hold the runner. perl is on every macOS image.
limited() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
probe="$(dirname "$fixture")/url_probe"
lib="$fixture/Frameworks/libGPTCompat16.dylib"
xcrun swiftc -target arm64-apple-ios16.0-simulator -sdk "$sdk" -O \
  -Xlinker -rpath -Xlinker @executable_path/CompatFixture.app/Frameworks \
  -Xlinker -rpath -Xlinker /usr/lib/swift tools/url_parts.swift -o "$probe" || exit 1
codesign --force --sign - "$probe" >/dev/null 2>&1 || true
count=$(xcrun simctl spawn "$udid" "$probe" count) || { echo "url probe did not start" >&2; exit 1; }
[[ "$count" == 18 ]] || exit 1
mode=${4:-paired}
[[ "$mode" == paired || "$mode" == compat ]] || exit 2
answers="$result/url_compat.txt"
limited 120 xcrun simctl spawn "$udid" "$probe" compatall "$lib" > "$answers" 2>/dev/null || exit 1
[[ $(wc -l < "$answers") -eq $((count*12)) ]] || exit 1
out="$result/url_parts.tsv"
printf 'case\tgetter\tencoded\tsystem\tcompat\n' > "$out"
mismatch=0 traps=0 calls=0
names=(user password host path query fragment)
exec 3< "$answers"
for ((i = 0; i < count; i++)); do
  for g in 0 1 2 3 4 5; do
    for e in 1 0; do
      calls=$((calls + 1))
      IFS=$'\t' read -r ci cg ce cmp <&3 || exit 1
      [[ "$ci $cg $ce" == "$i $g $e" ]] || exit 1
      sys=skipped
      if [[ ! "$cmp" =~ ^(NIL|EMPTY|MATCH)$ ]]; then
        mismatch=$((mismatch + 1))
      elif [[ "$mode" == paired ]]; then
        sys=$(limited 90 xcrun simctl spawn "$udid" "$probe" system "$i" "$g" "$e" 2>/dev/null)
        rc=$?
        if [[ "$rc" == 133 && "$sys" == ready ]]; then
          sys="TRAP rc=$rc"
          traps=$((traps + 1))
          want=NIL; (( g == 3 )) && want=EMPTY
          [[ "$cmp" == "$want" ]] || mismatch=$((mismatch + 1))
        elif [[ "$rc" == 0 && "$sys" == ready$'\n'"$cmp" ]]; then
          sys=$cmp
        else
          sys="FAIL rc=$rc"
          mismatch=$((mismatch + 1))
        fi
      fi
      printf '%s\t%s\t%s\t%s\t%s\n' "$i" "${names[$g]}" "$e" "$sys" "$cmp" >> "$out"
    done
  done
done
exec 3<&-
echo "URL parts calls=$calls system_traps=$traps compat=1 mismatches=$mismatch mode=$mode" | tee "$result/url_parts.txt"
(( mismatch == 0 ))
