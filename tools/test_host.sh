#!/bin/bash
# Standalone iOS 16.4 self-tests. This path uses only the freshly built simulator
# libraries. It does not fetch, patch or inspect the application.
set -euo pipefail
cd "$(dirname "$0")/.."
B="$PWD/build/iphonesimulator"
R="$PWD/work/result"
mkdir -p "$R"
TMP=$(mktemp -d "$PWD/work/test-host.XXXXXXXX")
APP="$TMP/CompatFixture.app"
ID=org.compat16.fixture
mkdir -p "$APP/Frameworks"
for f in libswiftObservation libswiftSynchronization libGPTCompat16; do
  cp "$B/$f.dylib" "$APP/Frameworks/"
  codesign --force --sign - "$APP/Frameworks/$f.dylib"
done
cat > "$APP/Info.plist" <<'EOF'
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
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
# Force the fixture to link the shim even though its normal entry point is a constructor.
xcrun clang -target arm64-apple-ios16.0-simulator -isysroot "$SDK" -fobjc-arc -fmodules \
  tools/test_host.m -framework UIKit -framework Foundation -Wl,-needed_framework,MetricKit \
  -Wl,-rpath,@executable_path/Frameworks -Wl,-rpath,/usr/lib/swift \
  "$APP/Frameworks/libswiftObservation.dylib" "$APP/Frameworks/libswiftSynchronization.dylib" \
  "$APP/Frameworks/libGPTCompat16.dylib" -o "$APP/CompatFixture"
codesign --force --sign - "$APP"
otool -L "$APP/CompatFixture" | grep -E '@rpath/|UIKit.framework|MetricKit.framework' > "$R/fixture_links.txt"
grep -q '@rpath/libGPTCompat16.dylib' "$R/fixture_links.txt"
WAIT=${WAIT:-60}
[[ "$WAIT" =~ ^[1-9][0-9]*$ ]] && (( WAIT <= 900 )) || { echo 'Invalid fixture duration'; exit 2; }
UDID=$(xcrun simctl create compat-fixture "iPhone 14" com.apple.CoreSimulator.SimRuntime.iOS-16-4)
xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b > /dev/null
xcrun simctl install "$UDID" "$APP"
# The compatibility constructor schedules CC_SELFTEST and CC_OBSTEST once. Disable
# the app-specific dumps, automation, survey and route diagnostics in this fixture.
export SIMCTL_CHILD_CC_TEST_HOST=1 SIMCTL_CHILD_CC_DUMP_AT=3600
read -r -a settings <<< "${EXTRA_ENV:-CC_TEST_HOST=1}"
for kv in "${settings[@]}"; do
  case "$kv" in
    CC_SELFTEST=*|CC_OBSTEST=*|CC_OBS_*=*|CC_OBJC_INV=*|CC_OBJC_INV_AT=*|CC_SAFETY_TEST=*|CC_SELCHECK=*|CC_BORDER_REGISTER=1)
      export "SIMCTL_CHILD_$kv" ;;
  esac
done
touch "$TMP/launch-start"
if xcrun simctl launch --stdout="$R/stdout.txt" --stderr="$R/stderr.txt" "$UDID" "$ID" | tee "$R/launch.txt"; then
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
  python3 tools/objc_gap.py verify data/objc_candidates.tsv "$R" > "$R/objc_verify.txt" 2>&1 || true
fi
cat "$R/running.txt" "$R/test_host.txt" "$R/crash_summary.txt" 2>/dev/null || true
grep -E 'DONE |FAIL |\[test-host\]|not found|Library not loaded|Symbol not found' "$R/stderr.txt" | tail -60 || true
[ -s "$R/test_host.txt" ] && grep -q 'observation=1' "$R/test_host.txt" || { echo 'Fixture did not reach the scene'; exit 1; }
grep -Eq '^[[:space:]]*[1-9][0-9]*[[:space:]]' "$R/running.txt" || { echo 'Fixture exited prematurely'; exit 1; }
# A live scene alone does not prove that any test ran. Preserve the individual
# logs and fail the fixture if a requested test did not report a passing result.
python3 - "$R" <<'PY' | tee "$R/fixture_checks.txt"
import os, pathlib, re, sys
root = pathlib.Path(sys.argv[1])
def env(key): return os.getenv('SIMCTL_CHILD_CC_' + key, '')
def read(name):
    p = root / name
    return p.read_text(errors='replace') if p.is_file() else ''
names = set(filter(None, env('SELFTEST').split(',')))
if env('SAFETY_TEST') == '1': names.add('safety')
bad = 0
for name in sorted(names):
    if not re.fullmatch(r'[A-Za-z0-9_]+', name):
        bad += 1
        print('FAIL invalid test name')
        continue
    output = read('safety_test.txt' if name == 'safety' else f'selftest_{name}.txt')
    result = re.search(rf'DONE {name} pass=(\d+) fail=(\d+)', output)
    ok = result and int(result[1]) > 0 and int(result[2]) == 0
    bad += int(not ok)
    print('PASS' if ok else 'FAIL', result[0] if result else name + ' incomplete')
obs = read('obstest.txt')
for mode in env('OBSTEST'):
    marker = {'0':'mode=0 done control', '1':'mode=1 done PASS', 's':'PASS stream '}.get(mode)
    if marker:
        ok = marker in obs
        bad += int(not ok)
        print('PASS' if ok else 'FAIL', 'observation', mode)
if env('OBJC_INV') == '1':
    inv, smoke, verification = read('objc_gap.txt'), read('objc_smoke.txt'), read('objc_verify.txt')
    ok = bool(re.search(r'unresolved pairs: \d+ of [1-9]\d* mandatory', inv)
              and 'STRONG-MISSING=0' in inv and 'PASS ' in smoke
              and 'FAIL ' not in smoke and 'EXCEPTION' not in smoke
              and re.search(r'unreviewed gaps=0$', verification, re.M)
              and re.search(r'inventory or ABI errors=0$', verification, re.M))
    bad += int(not ok)
    print('PASS' if ok else 'FAIL', 'inventory completion and smoke. Review objc_verify.txt separately.')
sys.exit(bool(bad))
PY
