#!/bin/bash
# Run a single coordinate tap or drag against the pre-launched public test fixture.
# The target is a standalone UI testing bundle without an associated app:
# Xcode must not install or launch an app on behalf of this test.
set -euo pipefail
udid=$1
result=$2
here=$(cd "$(dirname "$0")" && pwd)
[ -d "$result" ]
[[ "$udid" =~ ^[0-9A-Fa-f-]+$ ]] || exit 2
unset ASSETS_TOKEN GH_TOKEN
out="$result/touch.txt"
echo 'fixture=org.compat16.fixture probe=starting' > "$out"
tmp=$(mktemp -d "$PWD/work/focus.XXXXXXXX")
project="$tmp/Focus.xcodeproj"
mkdir -p "$project/xcshareddata/xcschemes"
case "${3:-codextouch}" in
    codextouch) source_file=FocusTouch.swift; method=testColdComposer; proof='three first taps and keyboards visible' ;;
    controltouch) source_file=ControlTouch.swift; method=testPriorityAndControls; proof='tap hold cancel and scroll' ;;
    sheetdrag) source_file=SheetDrag.swift; method=testLibraryDismiss; proof='one drag and sheet dismissed' ;;
    *) exit 2 ;;
esac
cp "$here/$source_file" "$tmp/FocusTouch.swift"
cat > "$project/project.pbxproj" <<'PBX'
// !$*UTF8*$!
{
 archiveVersion = 1;
 classes = {};
 objectVersion = 56;
 objects = {
  100000000000000000000001 = {
   isa = PBXProject;
   buildConfigurationList = 10000000000000000000000A;
   compatibilityVersion = "Xcode 14.0";
   developmentRegion = en;
   hasScannedForEncodings = 0;
   knownRegions = (en, Base,);
   mainGroup = 100000000000000000000002;
   productRefGroup = 100000000000000000000003;
   projectDirPath = "";
   projectRoot = "";
   targets = (100000000000000000000004,);
  };
  100000000000000000000002 = {
   isa = PBXGroup; sourceTree = "<group>";
   children = (100000000000000000000005, 100000000000000000000003,);
  };
  100000000000000000000003 = {
   isa = PBXGroup; name = Products; sourceTree = "<group>";
   children = (100000000000000000000006,);
  };
  100000000000000000000004 = {
   isa = PBXNativeTarget;
   buildConfigurationList = 10000000000000000000000B;
   buildPhases = (100000000000000000000008, 100000000000000000000009,);
   buildRules = ();
   dependencies = ();
   name = FocusTouch;
   productName = FocusTouch;
   productReference = 100000000000000000000006;
   productType = "com.apple.product-type.bundle.ui-testing";
  };
  100000000000000000000005 = {
   isa = PBXFileReference; lastKnownFileType = sourcecode.swift;
   path = FocusTouch.swift; sourceTree = "<group>";
  };
  100000000000000000000006 = {
   isa = PBXFileReference; explicitFileType = wrapper.cfbundle;
   includeInIndex = 0; path = FocusTouch.xctest; sourceTree = BUILT_PRODUCTS_DIR;
  };
  100000000000000000000007 = {isa = PBXBuildFile; fileRef = 100000000000000000000005; };
  100000000000000000000008 = {
   isa = PBXSourcesBuildPhase; buildActionMask = 2147483647;
   files = (100000000000000000000007,); runOnlyForDeploymentPostprocessing = 0;
  };
  100000000000000000000009 = {
   isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647;
   files = (); runOnlyForDeploymentPostprocessing = 0;
  };
  10000000000000000000000A = {
   isa = XCConfigurationList; buildConfigurations = (10000000000000000000000C,);
   defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug;
  };
  10000000000000000000000B = {
   isa = XCConfigurationList; buildConfigurations = (10000000000000000000000D,);
   defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug;
  };
  10000000000000000000000C = {
   isa = XCBuildConfiguration; name = Debug; buildSettings = {
    SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 16.0;
    CLANG_ENABLE_MODULES = YES; SWIFT_VERSION = 5.0;
    SWIFT_OPTIMIZATION_LEVEL = "-Onone"; ONLY_ACTIVE_ARCH = YES;
   };
  };
  10000000000000000000000D = {
   isa = XCBuildConfiguration; name = Debug; buildSettings = {
    GENERATE_INFOPLIST_FILE = YES;
    PRODUCT_BUNDLE_IDENTIFIER = org.compat16.FocusTouch;
    PRODUCT_NAME = "$(TARGET_NAME)";
    SUPPORTED_PLATFORMS = iphonesimulator;
    TARGETED_DEVICE_FAMILY = 1;
    LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks", "@loader_path/Frameworks",);
   };
  };
 };
 rootObject = 100000000000000000000001;
}
PBX
cat > "$project/xcshareddata/xcschemes/FocusTouch.xcscheme" <<'SCHEME'
<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1640" version="1.7">
 <BuildAction parallelizeBuildables="NO" buildImplicitDependencies="YES">
  <BuildActionEntries>
   <BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="NO">
    <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="100000000000000000000004" BuildableName="FocusTouch.xctest" BlueprintName="FocusTouch" ReferencedContainer="container:Focus.xcodeproj"/>
   </BuildActionEntry>
  </BuildActionEntries>
 </BuildAction>
 <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="NO">
  <Testables>
   <TestableReference skipped="NO" parallelizable="NO">
    <BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="100000000000000000000004" BuildableName="FocusTouch.xctest" BlueprintName="FocusTouch" ReferencedContainer="container:Focus.xcodeproj"/>
   </TestableReference>
  </Testables>
 </TestAction>
</Scheme>
SCHEME

# One runner process group, separate from the relay shell, simctl and fixture.
# Xcode's destination timeout alone does not bound test-manager startup.
rc=0
export CC_RUNNER_LIMIT=125
if [[ "$method" == testColdComposer ]]; then export CC_RUNNER_LIMIT=455; fi
python3 - "$tmp/runner.log" "$out" xcodebuild test -jobs 2 \
  -project "$project" -scheme FocusTouch -configuration Debug \
  -destination "platform=iOS Simulator,id=$udid" -destination-timeout 30 \
  -derivedDataPath "$tmp/Derived" -resultBundlePath "$tmp/Result.xcresult" \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  -disableAutomaticPackageResolution -skipPackageUpdates <<'RUN' || rc=$?
import os, signal, subprocess, sys, time
start = time.monotonic()
with open(sys.argv[1], 'wb') as log, open(sys.argv[2], 'a') as out:
    limit = int(os.environ['CC_RUNNER_LIMIT'])
    def run(cmd):
        child = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT,
                                 stdin=subprocess.DEVNULL, start_new_session=True)
        try:
            return child.wait(timeout=max(1, limit - (time.monotonic()-start)))
        except subprocess.TimeoutExpired:
            print(f"timeout={limit}", file=out)
            try:
                os.killpg(child.pid, signal.SIGTERM)
                child.wait(timeout=5)
            except ProcessLookupError:
                pass
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(child.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
            return 124

    cmd = sys.argv[3:]
    if limit == 455:
        # On a fresh runtime the test manager can ask FBS to launch the
        # runner before the simulator has registered its bundle identifier.
        # Preinstall only this generated UI test runner, never the fixture.
        from pathlib import Path
        build = cmd[:]
        build[1] = 'build-for-testing'
        i = build.index('-resultBundlePath')
        del build[i:i+2]
        rc = run(build)
        print(f"runner_build={rc}", file=out, flush=True)
        if not rc:
            products = Path(cmd[cmd.index('-derivedDataPath')+1]) / 'Build/Products'
            apps = list(products.glob('*-iphonesimulator/FocusTouch-Runner.app'))
            device = cmd[cmd.index('-destination')+1].split('id=')[-1]
            if len(apps) == 1:
                simctl = ['xcrun', 'simctl']
                install = run(simctl + ['install', device, str(apps[0])])
                print(f"runner_install={install}", file=out, flush=True)
                if not install:
                    check = simctl + ['get_app_container', device, 'org.compat16.FocusTouch.xctrunner', 'app']
                    for _ in range(12):
                        if not run(check):
                            print("runner_registered=1", file=out, flush=True)
                            break
                        time.sleep(1)
            cmd[1] = 'test-without-building'
            rc = run(cmd)
    else:
        rc = run(cmd)
    print(f"runner_seconds={time.monotonic()-start:.1f}", file=out)
sys.exit(rc)
RUN
echo "xcodebuild=$rc" >> "$out"
for event in foreground target_ready tap_returned keyboard_visible keyboard_visible_0 keyboard_visible_1 keyboard_visible_2 hold_returned button_returned cancel_returned scroll_returned scroll_missing drag_returned sheet_gone dismiss_missing fixture_not_foreground \
    target_missing target_ambiguous target_not_hittable keyboard_already_present target_offscreen keyboard_missing; do
    if grep -Fq "CCTOUCH_$event" "$tmp/runner.log"; then echo "$event" >> "$out"; fi
done
if [[ "$rc" == 0 ]] && grep -Eq 'Executed 1 test, with 0 failures' "$tmp/runner.log" &&
   grep -Eq "Test Case .*$method.* passed " "$tmp/runner.log"; then
    echo "PASS $proof" >> "$out"
    cat "$out"
    exit 0
fi
echo "FAIL no confirmation of $proof" >> "$out"
# Keep phase markers and filtered startup/build diagnostics, never the
# runner log, environment, UI dumps, result bundle or element descriptions.
python3 - "$tmp/runner.log" > "$result/touch_build.txt" <<'DIAG'
import re, sys
raw = open(sys.argv[1], encoding="utf-8", errors="replace").read()
stages = {
    "build": r"^Build description |^Prepare packages|^ComputeTargetDependencyGraph",
    "compile": r"^SwiftCompile|^SwiftDriver|^SwiftEmitModule",
    "link": r"^Ld .*/FocusTouch",
    "sign": r"^CodeSign .*FocusTouch",
    "test_started": r"Testing started|Test Suite .+ started",
    "case_started": r"Test Case .+ started",
    "case_passed": r"Test Case .+ passed",
    "case_failed": r"Test Case .+ failed",
    "test_failed": r"TEST FAILED|Testing failed:",
}
for k, pattern in stages.items():
    if re.search(pattern, raw, re.M): print('phase=' + k)
# Xcode prints the launcher's NSError as one or more indented lines
# directly below "Testing failed:". These lines are lost to grep error:.
issue = re.compile(r"error:|failed|failure|timed? ?out|timeout|unable|could not|couldn.t|"
                   r"did not|unexpected|Domain=|NSLocalizedDescription|test manager|"
                   r"testing support|connection invalid|lost connection|not installed|"
                   r"violat|cannot|not found|not available|not supported|exited|terminated", re.I)
private = re.compile(r'(?i:authorization|bearer|cookie|token|secret|password|credential|'
                     r'UI hierarchy|descendants matching|accessibility|snapshot of|label:|value:|'
                     r'\b(?:env|export)\b)|[A-Z_]{5,}=|(?:^|\s)-[IDF]/')
keep, tail = [], 0
for row in raw.splitlines():
    s = row.strip()
    if not s:
        tail = 0
        continue
    if 'Testing failed:' in s:
        tail = 5
    elif not tail and not issue.search(s):
        continue
    elif tail:
        tail -= 1
    if 'xcodebuild test ' in s: continue
    if private.search(s) or s.startswith(('cd ', 'clang ', 'builtin-', 'swift-')): continue
    s = re.sub(r'\x1b\[[0-9;]*m', '', s)
    s = re.sub(r'\b[\w.+-]+://\S+', '<url>', s)
    s = re.sub(r'(?<!\w)/[^\s,;()]+/FocusTouch\.swift:', 'FocusTouch.swift:', s)
    s = re.sub(r'(?<!\w)/[^\s,;()]+', '<path>', s)
    s = re.sub(r'\b[\da-fA-F]{8}(?:-[\da-fA-F]{4}){3}-[\da-fA-F]{12}\b|0x[\da-fA-F]+', '<id>', s)
    s = re.sub(r'\b[A-Za-z0-9_+=-]{40,}\b', '<id>', s)
    if s not in keep: keep.append(s)
for s in keep[-16:]: print(s[:400])
DIAG
cat "$out" "$result/touch_build.txt"
exit 1
