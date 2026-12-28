#!/bin/bash
# Build the shared iOS 16 back-fill libraries (run on macOS with Xcode):
#   libswiftObservation.dylib     — Swift 6.1.2 Observation sources (real)
#   libswiftSynchronization.dylib — Mutex/_Cell layout clone
#   libGPTCompat16.dylib          — runtime shims + real back-fills + trap stubs for the rest
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/app_profile.sh
REPORTS=(apps/*/data/report_*.txt)
echo "== APP=$APP, shared library from ${#REPORTS[@]} reports"
PLATFORM=${PLATFORM:-iphoneos}
SDK=$(xcrun --sdk $PLATFORM --show-sdk-path)
T=arm64-apple-ios16.0; [ $PLATFORM = iphonesimulator ] && T=arm64-apple-ios16.0-simulator
B=build/$PLATFORM; mkdir -p $B
AVAIL=()
for v in 5.0 5.1 5.2 5.3 5.4 5.5 5.6 5.7 5.8 5.9 5.10 6.0 6.1 6.2; do
  AVAIL+=(-Xfrontend -define-availability -Xfrontend "SwiftStdlib $v:macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, visionOS 1.0")
done
SW=(xcrun swiftc -target $T -sdk "$SDK" -parse-as-library -O -swift-version 5)
# What the libraries are built from, compiled into libGPTCompat16 and libswiftObservation (launch line of the log).
BID="-DCC_BUILD_ID=\"$(git rev-parse --short HEAD 2>/dev/null || echo nogit)\""

echo '== Observation'
xcrun clang -target $T -isysroot "$SDK" -O2 "$BID" -c vendor/Observation/obs_support.c -o $B/obs_support.o
"${SW[@]}" -module-name Observation -enable-library-evolution "${AVAIL[@]}" \
  -Xfrontend -disable-implicit-string-processing-module-import \
  -emit-library -o $B/libswiftObservation.dylib \
  vendor/Observation/Locking.swift vendor/Observation/Observable.swift vendor/Observation/ObservationRegistrar.swift \
  vendor/Observation/ObservationTracking.swift vendor/Observation/ThreadLocal.swift $B/obs_support.o -framework CoreFoundation \
  -Xlinker -install_name -Xlinker @rpath/libswiftObservation.dylib

echo '== Synchronization'
# See patch_bin.py. Keep the ActivityKit ordinal, including weak references
# guarded by 16.2 availability checks, and let dyld choose the installed image.
activity_paths() {
  install_name_tool -change /System/Library/Frameworks/ActivityKit.framework/ActivityKit \
    @rpath/ActivityKit.framework/ActivityKit -add_rpath /System/Library/Frameworks \
    -add_rpath /System/Library/PrivateFrameworks "$1"
}
"${SW[@]}" -module-name Synchronization -enable-library-evolution \
  -emit-library -o $B/libswiftSynchronization.dylib vendor/Synchronization/Synchronization.swift \
  vendor/Synchronization/SystemSection.swift vendor/Synchronization/SystemPresentation.swift \
  vendor/Synchronization/SystemActivity.swift -Xlinker -headerpad -Xlinker 1000 \
  -Xlinker -install_name -Xlinker @rpath/libswiftSynchronization.dylib
activity_paths $B/libswiftSynchronization.dylib

echo '== GPTCompat16 objects'
# Simulator A/B only. Keep device builds independent of the workflow input.
if [[ "$PLATFORM" == iphonesimulator && " ${EXTRA_ENV:-} " == *" CC_LEGACY_LAZY=1 "* ]]; then
  SW+=(-D CC_LEGACY_LAZY)
fi
# every shim/*.m, *.mm, *.c, *.cpp, *.s is compiled: a new source file needs no change here
shopt -s nullglob
# Select simulator diagnostics independently of the shared device library.
# Profiles without inventory data must not silently use the 328 table.
INV_HEADER="../$APP_DATA/ObjCInventoryData.inc"
INV_CANDIDATES=${CC_INV_CANDIDATES:-"$APP_DATA/objc_candidates.tsv"}
if [[ "$PLATFORM" == iphonesimulator && -f "$INV_CANDIDATES" ]]; then
  python3 tools/objc_gap.py inc "$INV_CANDIDATES" "$APP_DATA/objc_app_objc.tsv" "$B/ObjCInventoryData.inc"
  INV_HEADER="../$B/ObjCInventoryData.inc"
fi
# Independent fixture only. Rebuild without the new AX and picker shims for
# the objc342 negative control, retaining the identical test and profile.
BEFORE=0
if [[ "$PLATFORM" == iphonesimulator && " ${EXTRA_ENV:-} " == *" CC_TEST_HOST=1 "* &&
      " ${EXTRA_ENV:-} " == *" CC_OBJC342_BEFORE=1 "* ]]; then
  BEFORE=1
  echo '== objc342 control: no picker or accessibility block backfills'
fi
COBJS=()
for f in shim/*.m; do
  if [[ $BEFORE == 1 && ( $f == shim/Picker16.m || $f == shim/AccessibilityBlocks.m ) ]]; then continue; fi
  o=$B/m_$(basename "$f" .m).o;     xcrun clang -target $T -isysroot "$SDK" -fno-objc-arc -fmodules -O2 "$BID" "-DCC_INV_HEADER=\"$INV_HEADER\"" -c "$f" -o "$o"; COBJS+=("$o"); done
for f in shim/*.mm;  do o=$B/mm_$(basename "$f" .mm).o;   xcrun clang++ -target $T -isysroot "$SDK" -fno-objc-arc -fmodules -std=c++20 -O2 -c "$f" -o "$o"; COBJS+=("$o"); done
for f in shim/*.c;   do o=$B/c_$(basename "$f" .c).o;     xcrun clang -target $T -isysroot "$SDK" -O2 -c "$f" -o "$o"; COBJS+=("$o"); done
for f in shim/*.cpp; do o=$B/cpp_$(basename "$f" .cpp).o; xcrun clang++ -target $T -isysroot "$SDK" -std=c++20 -O2 -c "$f" -o "$o"; COBJS+=("$o"); done
for f in shim/*.s;   do o=$B/s_$(basename "$f" .s).o;     xcrun clang -target $T -isysroot "$SDK" -c "$f" -o "$o"; COBJS+=("$o"); done
shopt -u nullglob
SWIFT_FILES=()
for f in shim/*.swift; do
  if [[ $BEFORE == 1 && $f == shim/Picker16.swift ]]; then continue; fi
  SWIFT_FILES+=("$f")
done
"${SW[@]}" -module-name GPTCompat16 -enable-library-evolution -wmo "${AVAIL[@]}" -c "${SWIFT_FILES[@]}" -o $B/compat.o
# iOS 17 conformances of iOS 16 types: compiled against a minimal fake SwiftUI interface (see shim/fake)
TRIPLE=arm64-apple-ios; [ $PLATFORM = iphonesimulator ] && TRIPLE=arm64-apple-ios-simulator
rm -rf $B/fake; mkdir -p $B/fake/SwiftUI.swiftmodule $B/mcache
cp shim/fake/SwiftUI.swiftinterface $B/fake/SwiftUI.swiftmodule/$TRIPLE.swiftinterface
python3 tools/border_sdk_probe.py "$SDK" "$TRIPLE" "$B/fake"
"${SW[@]}" -module-name GPTCompat16Conf -enable-library-evolution -I $B/fake -module-cache-path $B/mcache \
  -c shim/conf/Conformances.swift -o $B/conf.o
source tools/claude_floor_conf.sh
OBJS=($B/compat.o $B/conf.o "${COBJS[@]}")
LINK=(-Xlinker -install_name -Xlinker @rpath/libGPTCompat16.dylib -framework UIKit -framework Security -framework AVFAudio -framework AVFoundation -framework SwiftUI -lc++ $B/libswiftSynchronization.dylib)
echo '== pass 0 (no stubs, no aliases)'
"${SW[@]}" -module-name GPTCompat16 -emit-library -o $B/pass0.dylib "${OBJS[@]}" "${LINK[@]}"
# A system name this library both uses and exports as an alias would bind to the alias (the stand-in).
nm -uj $B/pass0.dylib > "$B/pass0_imports.txt"
if grep -q '7SwiftUI7SectionV' "$B/pass0_imports.txt"; then echo 'error: libGPTCompat16 names SwiftUI.Section' >&2; exit 1; fi
python3 tools/aliases.py $B/pass0.dylib $B/aliases.txt $B/defined.txt "${REPORTS[@]}"
python3 tools/redirects.py $B/pass0.dylib $B/aliases.txt $B/defined.txt
python3 tools/gen_stubs.py $B/stubs.s $B/defined.txt "${REPORTS[@]}"
xcrun clang -target $T -isysroot "$SDK" -c $B/stubs.s -o $B/stubs.o
xcrun clang -target $T -isysroot "$SDK" -c $B/wp.s -o $B/wp.o
# Preserve the name seen by older build ce024, without shipping its
# allocator or changing any client import. dyld forwards to Swift itself.
echo '_swift_allocateGenericValueMetadata' > "$B/system-reexports.txt"
echo '== link'
"${SW[@]}" -module-name GPTCompat16 -emit-library -o $B/libGPTCompat16.dylib "${OBJS[@]}" $B/stubs.o $B/wp.o "${LINK[@]}" \
  -Xlinker -reexported_symbols_list -Xlinker "$B/system-reexports.txt" \
  -Xlinker -alias_list -Xlinker $B/aliases.txt -Xlinker -headerpad -Xlinker 1000
activity_paths $B/libGPTCompat16.dylib
install_name_tool -change /usr/lib/swift/libswiftObservation.dylib @rpath/libswiftObservation.dylib $B/libGPTCompat16.dylib
echo '== check: every F/A target exported'
nm -gUj $B/libGPTCompat16.dylib | sort -u > $B/exported.txt
grep -hE '^[FA]	' "${REPORTS[@]}" | cut -f2 | sort -u > $B/want.txt
comm -23 $B/want.txt $B/exported.txt > $B/missing_exports.txt
python3 - "$B/libGPTCompat16.dylib" <<'PY'
import sys
from tools.os16_macho import scan
image = scan(sys.argv[1])
name = "_swift_allocateGenericValueMetadata"
assert name not in image["exports"]
assert [row for row in image["aliases"] if row[0] == name] == [
    [name, "/usr/lib/swift/libswiftCore.dylib", name]
], "Expected the native Swift metadata allocator, with no local replacement"
PY
# Strong binds added through a profile's genuine files outside the normal reports.
grep -qx '_swift_task_isCurrentExecutor' $B/exported.txt || echo '_swift_task_isCurrentExecutor' >> $B/missing_exports.txt
grep -hE '^D	' "${REPORTS[@]}" | cut -f2 | sort -u | comm -23 - $B/exported.txt > $B/missing_data.txt
echo "data targets still NULL: $(wc -l < $B/missing_data.txt)"
echo "missing exports: $(wc -l < $B/missing_exports.txt)"; head -20 $B/missing_exports.txt
test ! -s $B/missing_exports.txt
# The Section stand-in must be the real type, not a trap stub or NULL: all four names must be aliases.
for s in '_$s7SwiftUI7SectionVMn' '_$s7SwiftUI7SectionVMa' \
         '_$s7SwiftUI7SectionVyxq_q0_GAA4ViewA2aERzAaER_AaER0_rlMc' \
         '_$s7SwiftUI7SectionVA2A4ViewRzAaDR_AA05EmptyD0VRs0_rlE6header7contentACyxq_AFGx_q_yXEtcfC'; do
  awk -v t="$s" '$2 == t { f = 1 } END { exit !f }' $B/aliases.txt || { echo "error: no alias for $s" >&2; exit 1; }
done
if [[ "$PLATFORM" == iphoneos ]]; then
  nm -gUj "$B/libswiftObservation.dylib" > "$B/obs_exports.txt"
  if grep -E '(_cc_selftest_|_cc_obs_selftest|_cc_obs_test_|_cc_obs_set_dyn_mode|_gptc_test_)' "$B/exported.txt" "$B/obs_exports.txt"; then
    echo "error: device library exports simulator self-test symbols" >&2
    exit 1
  fi
  grep -qx '__cc_obs_report' "$B/obs_exports.txt"
  # Entries the shim looks up by name: the counters, the update-link marker and the build identity.
  for s in __cc_obs_perf2 __cc_obs_in_link __cc_obs_build; do grep -qx "$s" "$B/obs_exports.txt" || { echo "error: $s not exported" >&2; exit 1; }; done
  echo 'Device observation reporter present, no test entry points'
fi
for f in $B/libswiftObservation.dylib $B/libswiftSynchronization.dylib $B/libGPTCompat16.dylib; do
  codesign -f -s - $f; otool -L $f | head -12
done
nm -gUj $B/libswiftObservation.dylib | grep -c '^_\$s11Observation' || true
nm -gUj $B/libswiftSynchronization.dylib
