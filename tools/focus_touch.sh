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
    codextouch) source_file=FocusTouch.swift; method=testColdComposer; proof='one tap and keyboard visible' ;;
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

# No parallel clones, no attachments, launcher logs or test bundles in work/result.
rc=0
xcodebuild test -project "$project" -scheme FocusTouch -configuration Debug \
  -destination "platform=iOS Simulator,id=$udid" -destination-timeout 35 \
  -derivedDataPath "$tmp/Derived" -resultBundlePath "$tmp/Result.xcresult" \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  -disableAutomaticPackageResolution -skipPackageUpdates \
  > "$tmp/runner.log" 2>&1 || rc=$?
echo "xcodebuild=$rc" >> "$out"
for event in foreground target_ready tap_returned keyboard_visible hold_returned button_returned cancel_returned scroll_returned scroll_missing drag_returned sheet_gone dismiss_missing fixture_not_foreground \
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
# Retain only build diagnostics for this synthetic target. XCTest diagnostics
# may contain arbitrary element descriptions, so map those to fixed categories.
sed -nE 's/^.*FocusTouch\.swift:([0-9]+:[0-9]+: (fatal )?error: .*)$/FocusTouch.swift:\1/p' \
  "$tmp/runner.log" | head -10 > "$result/touch_build.txt" || true
for problem in 'error: Could not resolve' 'Unable to find a destination' 'Failed to build' \
  'Testing failed' 'Failed to install' 'Failed to launch' 'Failed to load' 'not configured for the test action' \
  'Unable to read project' 'Failed to prepare' 'target application' 'Missing required module' \
  'Early unexpected exit' 'Timed out' 'No tests found' 'requires a development team'; do
    if grep -Fiq "$problem" "$tmp/runner.log"; then echo "$problem" >> "$out"; fi
done
cat "$out" "$result/touch_build.txt"
exit 1
