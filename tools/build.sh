#!/bin/bash
# Build the iOS 16 back-fill libraries for ChatGPT (run on macOS with Xcode):
#   libswiftObservation.dylib     — Swift 6.1.2 Observation sources (real)
#   libswiftSynchronization.dylib — Mutex/_Cell layout clone
#   libGPTCompat16.dylib          — runtime shims + real back-fills + trap stubs for the rest
set -euo pipefail
cd "$(dirname "$0")/.."
PLATFORM=${PLATFORM:-iphoneos}
SDK=$(xcrun --sdk $PLATFORM --show-sdk-path)
T=arm64-apple-ios16.0; [ $PLATFORM = iphonesimulator ] && T=arm64-apple-ios16.0-simulator
B=build/$PLATFORM; mkdir -p $B
AVAIL=()
for v in 5.0 5.1 5.2 5.3 5.4 5.5 5.6 5.7 5.8 5.9 5.10 6.0 6.1 6.2; do
  AVAIL+=(-Xfrontend -define-availability -Xfrontend "SwiftStdlib $v:macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, visionOS 1.0")
done
SW=(xcrun swiftc -target $T -sdk "$SDK" -parse-as-library -O -swift-version 5)

echo '== Observation'
xcrun clang -target $T -isysroot "$SDK" -O2 -c vendor/Observation/obs_support.c -o $B/obs_support.o
"${SW[@]}" -module-name Observation -enable-library-evolution "${AVAIL[@]}" \
  -Xfrontend -disable-implicit-string-processing-module-import \
  -emit-library -o $B/libswiftObservation.dylib \
  vendor/Observation/Locking.swift vendor/Observation/Observable.swift vendor/Observation/ObservationRegistrar.swift \
  vendor/Observation/ObservationTracking.swift vendor/Observation/ThreadLocal.swift $B/obs_support.o \
  -Xlinker -install_name -Xlinker @rpath/libswiftObservation.dylib

echo '== Synchronization'
"${SW[@]}" -module-name Synchronization -enable-library-evolution \
  -emit-library -o $B/libswiftSynchronization.dylib vendor/Synchronization/Synchronization.swift \
  -Xlinker -install_name -Xlinker @rpath/libswiftSynchronization.dylib

echo '== GPTCompat16 objects'
xcrun clang -target $T -isysroot "$SDK" -fno-objc-arc -fmodules -O2 -c shim/CompatObjC.m -o $B/objc.o
xcrun clang -target $T -isysroot "$SDK" -fno-objc-arc -fmodules -O2 -c shim/ObjC17.m -o $B/objc17.o
xcrun clang -target $T -isysroot "$SDK" -O2 -c shim/missing.c -o $B/missing.o
xcrun clang -target $T -isysroot "$SDK" -O2 -c shim/mangled.c -o $B/mangled.o
xcrun clang -target $T -isysroot "$SDK" -O2 -c shim/KeychainCompat.c -o $B/keychain.o
xcrun clang -target $T -isysroot "$SDK" -O2 -c shim/ConcurrencyCompat.c -o $B/conc.o
xcrun clang -target $T -isysroot "$SDK" -O2 -c shim/WitnessFill.c -o $B/wfill.o
xcrun clang -target $T -isysroot "$SDK" -O2 -c shim/Batch5.c -o $B/b5c.o
xcrun clang -target $T -isysroot "$SDK" -c shim/runtime.s -o $B/runtime.o
xcrun clang -target $T -isysroot "$SDK" -c shim/runtime2.s -o $B/runtime2.o
"${SW[@]}" -module-name GPTCompat16 -enable-library-evolution -wmo "${AVAIL[@]}" -c shim/*.swift -o $B/compat.o
# iOS 17 conformances of iOS 16 types: compiled against a minimal fake SwiftUI interface (see shim/fake)
TRIPLE=arm64-apple-ios; [ $PLATFORM = iphonesimulator ] && TRIPLE=arm64-apple-ios-simulator
rm -rf $B/fake; mkdir -p $B/fake/SwiftUI.swiftmodule $B/mcache
cp shim/fake/SwiftUI.swiftinterface $B/fake/SwiftUI.swiftmodule/$TRIPLE.swiftinterface
"${SW[@]}" -module-name GPTCompat16Conf -enable-library-evolution -I $B/fake -module-cache-path $B/mcache \
  -c shim/conf/Conformances.swift -o $B/conf.o
OBJS=($B/compat.o $B/conf.o $B/objc.o $B/objc17.o $B/missing.o $B/mangled.o $B/keychain.o $B/conc.o $B/wfill.o $B/b5c.o $B/runtime.o $B/runtime2.o)
LINK=(-Xlinker -install_name -Xlinker @rpath/libGPTCompat16.dylib -framework UIKit -framework Security -framework AVFAudio -framework AVFoundation -framework SwiftUI)
echo '== pass 0 (no stubs, no aliases)'
"${SW[@]}" -module-name GPTCompat16 -emit-library -o $B/pass0.dylib "${OBJS[@]}" "${LINK[@]}"
python3 tools/aliases.py $B/pass0.dylib $B/aliases.txt $B/defined.txt data/report_*.txt
python3 tools/gen_stubs.py $B/stubs.s $B/defined.txt data/report_*.txt
xcrun clang -target $T -isysroot "$SDK" -c $B/stubs.s -o $B/stubs.o
xcrun clang -target $T -isysroot "$SDK" -c $B/wp.s -o $B/wp.o
echo '== link'
"${SW[@]}" -module-name GPTCompat16 -emit-library -o $B/libGPTCompat16.dylib "${OBJS[@]}" $B/stubs.o $B/wp.o "${LINK[@]}" \
  -Xlinker -alias_list -Xlinker $B/aliases.txt
install_name_tool -change /usr/lib/swift/libswiftObservation.dylib @rpath/libswiftObservation.dylib $B/libGPTCompat16.dylib
echo '== check: every F/A target exported'
nm -gUj $B/libGPTCompat16.dylib | sort -u > $B/exported.txt
grep -hE '^[FA]	' data/report_*.txt | cut -f2 | sort -u > $B/want.txt
comm -23 $B/want.txt $B/exported.txt > $B/missing_exports.txt || true
grep -hE '^D	' data/report_*.txt | cut -f2 | sort -u | comm -23 - $B/exported.txt > $B/missing_data.txt || true
echo "data targets still NULL: $(wc -l < $B/missing_data.txt)"
echo "missing exports: $(wc -l < $B/missing_exports.txt)"; head -20 $B/missing_exports.txt
test ! -s $B/missing_exports.txt
for f in $B/libswiftObservation.dylib $B/libswiftSynchronization.dylib $B/libGPTCompat16.dylib; do
  codesign -f -s - $f; otool -L $f | head -12
done
nm -gUj $B/libswiftObservation.dylib | grep -c '^_\$s11Observation' || true
nm -gUj $B/libswiftSynchronization.dylib
