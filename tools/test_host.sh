#!/bin/bash
# Standalone iOS 16 self-tests. This path uses only the freshly built simulator
# libraries. It does not fetch, patch or inspect the application.
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/app_profile.sh
B="$PWD/build/iphonesimulator"
R="$PWD/work/result${HOST_GROUP:+/$HOST_GROUP}"
mkdir -p "$R"
TMP=$(mktemp -d "$PWD/work/test-host.XXXXXXXX")
FIXTURE="$TMP/CompatFixture.app"
ID=org.compat16.fixture
mkdir -p "$FIXTURE/Frameworks"
for f in libswiftObservation libswiftSynchronization libGPTCompat16; do
  cp "$B/$f.dylib" "$FIXTURE/Frameworks/"
  codesign --force --sign - "$FIXTURE/Frameworks/$f.dylib"
done
cat > "$FIXTURE/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.compat16.fixture</string>
<key>CFBundleExecutable</key><string>CompatFixture</string>
<key>CFBundleName</key><string>CompatFixture</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
<key>LSRequiresIPhoneOS</key><true/>
<key>UIDeviceFamily</key><array><integer>1</integer></array>
<key>MinimumOSVersion</key><string>16.0</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
 <key>UIApplicationSupportsMultipleScenes</key><false/>
 <key>UISceneConfigurations</key><dict>
  <key>UIWindowSceneSessionRoleApplication</key><array><dict>
   <key>UISceneConfigurationName</key><string>Local</string>
   <key>UISceneDelegateClassName</key><string>CCFixtureScene</string>
  </dict></array>
 </dict>
</dict>
</dict></plist>
EOF
host_main=tools/test_host.m
if [[ " ${EXTRA_ENV:-} " == *" CC_SELFTEST=coverwindow"* ]]; then
  host_main=tools/cover_window.m
  # Let SwiftUI supply the scene delegate for the WindowGroup fixture.
  plutil -remove UIApplicationSceneManifest.UISceneConfigurations "$FIXTURE/Info.plist"
fi
if [[ " ${EXTRA_ENV:-} " == *" CC_TEST_OBS_SWITCH=1 "* ]]; then
  plutil -insert GPTCompat16ObsDyn -integer 0 "$FIXTURE/Info.plist"
  plutil -insert GPTCompat16ObsUnmask -bool NO "$FIXTURE/Info.plist"
  plutil -insert GPTCompat16ObsPump -bool NO "$FIXTURE/Info.plist"
fi
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
# Force the fixture to link the shim even though its normal entry point is a constructor.
tap_args=()
if [[ " ${EXTRA_ENV:-} " == *" CC_SELFTEST=codexlocaltap "* ]]; then
  tap_args=(tools/FixtureCodexTap.m -DCC_FIXTURE_LOCAL_TOUCH=1 -Wl,-export_dynamic)
fi
if [[ "$host_main" == tools/cover_window.m ]]; then
  xcrun clang -target arm64-apple-ios16.0-simulator -isysroot "$SDK" -fobjc-arc -fmodules \
    -c "$host_main" -o "$TMP/window.o"
  xcrun swiftc -target arm64-apple-ios16.0-simulator -sdk "$SDK" -swift-version 5 \
    -parse-as-library tools/cover_client.swift "$TMP/window.o" \
    "$FIXTURE/Frameworks/libGPTCompat16.dylib" "$FIXTURE/Frameworks/libswiftObservation.dylib" \
    "$FIXTURE/Frameworks/libswiftSynchronization.dylib" -framework UIKit -framework Foundation \
    -Xlinker -needed_framework -Xlinker MetricKit \
    -Xlinker -rpath -Xlinker @executable_path/Frameworks -Xlinker -rpath -Xlinker /usr/lib/swift \
    -o "$FIXTURE/CompatFixture"
  # A source call alone cannot establish which provider the executable used.
  nm -m "$FIXTURE/CompatFixture" | grep -E '7SwiftUI(4ViewPAAE11environment|11EnvironmentVyACy).*Observation' \
    > "$R/cover_bindings.txt"
  [[ $(grep -c 'from libGPTCompat16' "$R/cover_bindings.txt") -ge 3 ]]
else
xcrun clang -target arm64-apple-ios16.0-simulator -isysroot "$SDK" -fobjc-arc -fmodules \
  tools/test_host.m ${tap_args[@]+"${tap_args[@]}"} -framework UIKit -framework Foundation -Wl,-needed_framework,MetricKit \
  -Wl,-rpath,@executable_path/Frameworks -Wl,-rpath,/usr/lib/swift \
  "$FIXTURE/Frameworks/libswiftObservation.dylib" "$FIXTURE/Frameworks/libswiftSynchronization.dylib" \
  "$FIXTURE/Frameworks/libGPTCompat16.dylib" -o "$FIXTURE/CompatFixture"
fi
codesign --force --sign - "$FIXTURE"
otool -L "$FIXTURE/CompatFixture" | grep -E '@rpath/|UIKit.framework|MetricKit.framework' > "$R/fixture_links.txt"
grep -q '@rpath/libGPTCompat16.dylib' "$R/fixture_links.txt"
WAIT=${WAIT:-60}
[[ "$WAIT" =~ ^[1-9][0-9]*$ ]] && (( WAIT <= 900 )) || { echo 'Invalid fixture duration'; exit 2; }
source tools/sim_runtime.sh
require_sim_runtime > "$R/runtime.txt"
UDID=$(xcrun simctl create compat-fixture "iPhone 14" "$SIM_ID")
trap 'xcrun simctl shutdown "$UDID" || true' EXIT
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b > /dev/null
if [[ " ${EXTRA_ENV:-} " == *" CC_LIBSYSTEM=1 "* || "${HOST_GROUP:-}" == os ]]; then
  bash tools/os16_device_probe.sh "$UDID" "$R/libsystem.tsv" || echo "libSystem probe incomplete" >&2
fi
xcrun simctl install "$UDID" "$FIXTURE"
# The compatibility constructor schedules CC_SELFTEST and CC_OBSTEST once. Disable
# the app-specific dumps, automation, survey and route diagnostics in this fixture.
export SIMCTL_CHILD_CC_TEST_HOST=1 SIMCTL_CHILD_CC_DUMP_AT=3600
read -r -a settings <<< "${EXTRA_ENV:-CC_TEST_HOST=1}"
for kv in "${settings[@]}"; do
  case "$kv" in
    CC_SIM_OFFLINE=1|CC_SELFTEST=*|CC_OBSTEST=*|CC_OBS_*=*|CC_OBJC_INV=*|CC_OBJC_INV_AT=*|CC_SAFETY_TEST=*|CC_SELCHECK=*|CC_BORDER_REGISTER=1)
      export "SIMCTL_CHILD_$kv" ;;
  esac
done
touch_status=0
touch "$TMP/launch-start"
if xcrun simctl launch --stdout="$R/stdout.txt" --stderr="$R/stderr.txt" "$UDID" "$ID" | tee "$R/launch.txt"; then
  case " $EXTRA_ENV " in
    *" CC_SELFTEST=codextouch "*) touch_case=codextouch; ready=cold.ready ;;
    *" CC_SELFTEST=controltouch "*) touch_case=controltouch; ready=control.ready ;;
    *" CC_SELFTEST=sheetdrag "*) touch_case=sheetdrag; ready=sheet.ready ;;
    *) touch_case= ;;
  esac
  if [[ -n "$touch_case" ]]; then
    for (( n=0; n<36; ++n )); do
      grep -Fq "PASS $ready " "$R/stderr.txt" && break
      sleep 1
    done
    bash tools/focus_touch.sh "$UDID" "$R" "$touch_case" || touch_status=$?
  fi
  for (( t=0; t<WAIT; t+=5 )); do
    if (( WAIT - t < 5 )); then sleep "$(( WAIT - t ))"; else sleep 5; fi
    xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep -F "$ID" > "$R/running.txt" || true
    grep -Eq '^[[:space:]]*[1-9][0-9]*[[:space:]]' "$R/running.txt" || break
  done
else
  : > "$R/running.txt"
fi
xcrun simctl io "$UDID" screenshot "$R/screen.png" >/dev/null 2>&1 || true
DATA=$(xcrun simctl get_app_container "$UDID" "$ID" data)
shopt -s nullglob
for f in "$DATA"/tmp/cc_out/*.{txt,tsv,log,json,png} "$DATA"/Documents/GPTCompat16*.log; do
  [[ -f "$f" ]] && cp "$f" "$R/"
done
# ReportCrash may publish the record after launchctl has already dropped the
# process. Retry incomplete records only for a stopped fixture. Never copy the
# original diagnostic or its path to the result directory.
deadline=$SECONDS
if ! grep -Eq '^[[:space:]]*[1-9][0-9]*[[:space:]]' "$R/running.txt"; then
  deadline=$((SECONDS + 15))
fi
while :; do
  : > "$TMP/fixture-summary.txt"
  for f in "$HOME"/Library/Logs/DiagnosticReports/CompatFixture*.ips; do
    [[ -s "$f" && "$f" -nt "$TMP/launch-start" ]] || continue
    python3 tools/ips_summary.py "$f" >> "$TMP/fixture-summary.txt" 2>/dev/null || true
  done
  if grep -q '^== simulator crash' "$TMP/fixture-summary.txt"; then
    cp "$TMP/fixture-summary.txt" "$R/crash_summary.txt"
    break
  fi
  if (( SECONDS >= deadline )); then break; fi
  sleep 1
done
if [ -f "$R/objc_gap.txt" ]; then
  python3 tools/objc_gap.py verify "$APP_DATA/objc_candidates.tsv" "$R" > "$R/objc_verify.txt" 2>&1 || true
fi
cat "$R/running.txt" "$R/test_host.txt" "$R/crash_summary.txt" 2>/dev/null || true
grep -E 'DONE |FAIL |\[test-host\]|not found|Library not loaded|Symbol not found' "$R/stderr.txt" | tail -60 || true
# Use the same assertion and diagnostic checks for both simulator processes.
fixture_status=0
python3 tools/sim_report.py "$R" --fixture || fixture_status=$?
if [[ " ${EXTRA_ENV:-} " == *sweep16* ]]; then
  bash tools/library_abort.sh "$UDID" "$FIXTURE" "$R"
fi
# Separate processes: a Foundation getter that traps must not end the fixture.
if [[ "${HOST_GROUP:-}" == os || "${HOST_GROUP:-}" == url ]]; then
  bash tools/url_parts.sh "$UDID" "$FIXTURE" "$R" || fixture_status=1
fi
if (( touch_status )); then exit "$touch_status"; fi
exit "$fixture_status"
