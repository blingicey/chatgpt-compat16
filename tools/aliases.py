#!/usr/bin/env python3
"""Pair our exported Swift symbols with the original iOS 17/18 names the app imports, for ld -alias_list.

usage: aliases.py <dylib_without_stubs> <out_alias_list> <out_defined_list> report1 [report2 ...]
  targets = F/A/D lines of apps/*/data/report_*.txt (default if no paths given)
  ours    = Swift exports of the pass-0 dylib, demangled
  Both demangled strings are normalised (SUBS: original type -> our CC type, drop "(extension in X):",
  conformance module " in X") and paired 1:1.
  out_defined_list = every target now provided (exported directly or via alias) -> gen_stubs skips them.
"""
import re, subprocess, sys

dylib, out_alias, out_defined, reports = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
if not reports:
    from app_profile import reports as all_reports
    reports = all_reports()
targets = {}
for r in reports:
    for line in open(r, encoding='utf-8'):
        m = re.match(r'^([FAD])\t(_\S+)$', line.rstrip('\n'))
        if m: targets[m.group(2)] = m.group(1)

exported = subprocess.run(['nm', '-gUj', dylib], capture_output=True, text=True, check=True).stdout.split()
exported_set = set(exported)

def demangle(names):
    if not names: return []
    r = subprocess.run(['xcrun', 'swift-demangle', '--compact'], input='\n'.join(names), capture_output=True, text=True, check=True)
    return r.stdout.split('\n')[:len(names)]

# original type (as demangled)  ->  our stand-in in module GPTCompat16
SUBS = [
    ('StoreKit.PurchaseIntent', 'GPTCompat16.CCPurchaseIntent'),
    ('AppIntents.ForegroundContinuableIntent', 'GPTCompat16.CCForegroundContinuableIntent'),
    ('__C.OS_dispatch_queue_serial.Attributes', 'GPTCompat16.CCSerialQueueAttributes'),
    ('SwiftUI.Bindable', 'GPTCompat16.CCBindable'),
    ('Swift.DiscontiguousSlice', 'GPTCompat16.CCDiscontiguousSlice'),
    ('Swift.DiscardingTaskGroup', 'GPTCompat16.CCDiscardingTaskGroup'),
    ('WidgetKit.ControlInfo', 'GPTCompat16.CCControlInfo'),
    ('WidgetKit.ControlCenter', 'GPTCompat16.CCControlCenter'),
    ('FinanceKit.FinanceStore', 'GPTCompat16.CCFinanceStore'),
    ('FinanceKit.AuthorizationStatus', 'GPTCompat16.CCFinanceAuthorizationStatus'),
    ('MarketplaceKit.AppDistributor', 'GPTCompat16.CCAppDistributor'),
    ('StoreKit.Transaction.Reason', 'GPTCompat16.CCTransactionReason'),
    ('SwiftUI.LazyState', 'GPTCompat16.CCLazyState'),
    ('SwiftUI.UIGestureRecognizerRepresentable','GPTCompat16.CCUIGestureRecognizerRepresentable'),  # also ...Context / ...CoordinateSpaceConverter
    ('SwiftUI.CoordinateSpaceProtocol','GPTCompat16.CCCoordinateSpaceProtocol'),
    ('SwiftUI.NamedCoordinateSpace','GPTCompat16.CCNamedCoordinateSpace'),
    ('SwiftUI.LocalCoordinateSpace','GPTCompat16.CCLocalCoordinateSpace'),
    ('SwiftUI.GlobalCoordinateSpace','GPTCompat16.CCGlobalCoordinateSpace'),
    ('SwiftUI.CustomHoverEffect','GPTCompat16.CCCustomHoverEffect'),
    ('SwiftUI.AutomaticHoverEffect','GPTCompat16.CCAutomaticHoverEffect'),
    ('SwiftUI.Color.Resolved', 'GPTCompat16.CCColorResolved'),
    ('SwiftUI.Text.Layout', 'GPTCompat16.CCTextLayout'),
    ('SwiftUI.Image.DynamicRange', 'GPTCompat16.CCImageDynamicRange'),
    ('SwiftUI.Gradient.ColorSpace', 'GPTCompat16.CCGradientColorSpace'),
    ('Accessibility._AccessibilityNotifications', 'GPTCompat16.CC_AccessibilityNotifications'),
    ('Accessibility.AccessibilityNotification.Announcement', 'GPTCompat16.CCAnnouncement'),
    ('Swift.ThrowingDiscardingTaskGroup', 'GPTCompat16.CCThrowingDiscardingTaskGroup'),
    ('Symbols.SymbolEffectOptions', 'GPTCompat16.CCSymbolEffectOptions'),
    ('Symbols.ReplaceSymbolEffect', 'GPTCompat16.CCReplaceSymbolEffect'),
    ('Symbols.AutomaticSymbolEffect', 'GPTCompat16.CCAutomaticSymbolEffect'),
    ('Symbols.ContentTransitionSymbolEffect', 'GPTCompat16.CCContentTransitionSymbolEffect'),
    ('Symbols.SymbolEffect', 'GPTCompat16.CCSymbolEffect'),
    ('UIKit.UISymbolEffectCompletionContext', 'GPTCompat16.CCUISymbolEffectCompletionContext'),
    ('SwiftUI.UnitCurve', 'GPTCompat16.CCUnitCurve'),
    ('SwiftUI.StrokeShapeView', 'GPTCompat16.CCStrokeShapeView'),
    ('SwiftUI.StrokeBorderShapeView', 'GPTCompat16.CCStrokeBorderShapeView'),
    ('AppIntents.IntentParameterDependency', 'GPTCompat16.CCIntentParameterDependency'),
    ('AppIntents.IntentProjection', 'GPTCompat16.CCIntentProjection'),
    ('AppIntents.IndexedEntity', 'GPTCompat16.CCIndexedEntity'),
    ('SwiftUI.UITraitBridgedEnvironmentKey', 'GPTCompat16.CCUITraitBridgedEnvironmentKey'),
    ('UIKit.UITrait', 'GPTCompat16.CCUITrait'),
    ('UIKit.UIMutableTraits', 'GPTCompat16.CCUIMutableTraits'),
    ('UIKit._UICustomRawRepresentableTraitDefinition', 'GPTCompat16.CC_UICustomRawRepresentableTraitDefinition'),
    ('DeveloperToolsSupport.ColorResource', 'GPTCompat16.CCColorResource'),
    ('DeveloperToolsSupport.ImageResource', 'GPTCompat16.CCImageResource'),
]
SUBS.extend(('Vision.' + name, 'GPTCompat16.CC' + name) for name in (
    'NormalizedRect', 'NormalizedPoint', 'CoordinateOrigin', 'VisionError', 'ImageRequestHandler',
    'PixelBufferObservation', 'InstanceMaskObservation', 'GenerateForegroundInstanceMaskRequest',
    'VisionRequest',
))
MODS = r'(Vision|WidgetKit|FinanceKit|MarketplaceKit|SwiftUI|UIKit|DeveloperToolsSupport|Dispatch|Foundation|_Concurrency|Swift|Observation|AppIntents|WidgetKit|Charts|StoreKit|MapKit|_MapKit_SwiftUI|CoreTransferable|Symbols|Accessibility|GPTCompat16Conf|GPTCompat16)'

AUTO = {}   # filled below: SwiftUI type missing on iOS 16 -> our GPTCompat16.CC<name>, found by name

def norm(d, is_target):
    if not is_target:   # labels we spell differently to keep our overloads out of the way (see AppIntentsCompat.swift)
        for l in ('requestDisambiguationDialog', 'supportedValues', 'supportedContentTypes', 'shortTitle'):
            d = d.replace('cc_' + l + ':', l + ':')
    if not is_target:   # our top-level stand-ins for stdlib free functions
        d = re.sub(r'(^|to )GPTCompat16\.withAnimation<', r'\1SwiftUI.withAnimation<', d)
        d = re.sub(r'(^|to )GPTCompat16\.(with[A-Za-z]+)<', r'\1Swift.\2<', d)
    if is_target:
        for a, b in SUBS: d = d.replace(a, b)
        if AUTO: d = re.sub(r'\bSwiftUI\.(\w+)', lambda m: AUTO.get(m.group(1), m.group(0)), d)
    d = d.replace('@Sendable ', '')   # our compiler drops Yb from these closure types; never the only difference
    d = d.replace('_const ', '')   # compile-time-constant parameter marker (Yt) is not spelled in our sources
    d = re.sub(r'\(extension in [^)]*\):', '', d)
    d = re.sub(r' in ' + MODS + r'$', ' in GPTCompat16', d)
    return d.strip()

swift_ours = [s for s in exported if s.startswith('_$s')]
ours_dem = demangle([s[1:] for s in swift_ours])
need = [s for s in targets if s not in exported_set and s.startswith('_$s')]
need_dem = demangle([s[1:] for s in need])

ours_types = set(re.findall(r'GPTCompat16\.CC(\w+)', '\n'.join(ours_dem)))
# Rule: a GPTCompat16.CC<Name> type is only ever written for a SwiftUI type iOS 16 does not have, so the name
# alone is enough (also covers helper types that only appear inside other signatures).
for n in ours_types: AUTO[n] = 'GPTCompat16.CC' + n
print('CC types (auto-mapped from SwiftUI.<Name>):', len(AUTO))

ours_by_norm = {}
for s, d in zip(swift_ours, ours_dem):
    ours_by_norm.setdefault(norm(d, False), []).append(s)

pairs, amb = [], []
for s, d in zip(need, need_dem):
    cand = ours_by_norm.get(norm(d, True), [])
    if len(cand) == 1: pairs.append((cand[0], s))
    elif len(cand) > 1: amb.append((s, cand))

# Witness tables (WP) of conformances to SwiftUI protocols: the app references SwiftUI's static WP directly, but our
# conformance to a protocol from another (resilient) module only has a runtime-instantiated table. wp.s exports a
# buffer under the target name and lists (buffer, our Mc); shim/WitnessFill.c copies the runtime table in at load.
paired = {t for _, t in pairs}
wp = []
for s, d in zip(need, need_dem):
    if s in paired or not s.endswith('WP') or not d.startswith('protocol witness table for '): continue
    cand = ours_by_norm.get(norm('protocol conformance descriptor for ' + d[len('protocol witness table for '):], True), [])
    cand = [c for c in cand if c.endswith('Mc')]
    if len(cand) == 1: wp.append((s, cand[0]))
import os
with open(os.path.join(os.path.dirname(out_alias), 'wp.s'), 'w') as f:
    f.write('    .section __DATA,__data\n    .p2align 3\n')
    for s, _ in wp: f.write(f'    .globl "{s}"\n"{s}":\n    .space 512\n')
    f.write('    .globl _gptc_wp_table\n_gptc_wp_table:\n')
    for s, c in wp: f.write(f'    .quad "{s}"\n    .quad "{c}"\n')
    f.write('    .quad 0\n    .quad 0\n')
print(f'witness tables filled at load: {len(wp)}')
for s, c in wp: print('  wp', s, '<-', c)

with open(out_alias, 'w') as f:
    for ours, tgt in pairs: f.write(f'{ours} {tgt}\n')
with open(out_defined, 'w') as f:
    for s in sorted(set(t for t in targets if t in exported_set) | {t for _, t in pairs} | {t for t, _ in wp}): f.write(s + '\n')
print(f'targets {len(targets)}: exported {sum(1 for t in targets if t in exported_set)}, aliased {len(pairs)}, ambiguous {len(amb)}')
for s, c in amb: print('  AMBIGUOUS', s, c)
for o, t in pairs: print('  alias', o, '->', t)

# G_* additions. This second, append-only matching pass cannot replace a
# direct export, an existing alias or a WP generated by the first pass.
SUBS.extend([
    ('ActivityKit.ActivityContent', 'GPTCompat16.CCActivityContent'),
    ('Swift.RangeSet', 'GPTCompat16.CCRangeSet'),
    ('Foundation.Date.AnchoredRelativeFormatStyle', 'GPTCompat16.CCAnchoredRelativeFormatStyle'),
    ('Foundation.Date.FormatStyle.Attributed', 'GPTCompat16.CCAttributedDateStyle'),
    ('Foundation.AttributeScopes.AccessibilityAttributes.AnnouncementPriorityAttribute',
     'GPTCompat16.CCAnnouncementPriorityAttribute'),
])
MODS = MODS[:-1] + '|AuthenticationServices|HealthKit|PassKit|ActivityKit)'

def g_pair_remaining():
    with open(out_defined) as f:
        done = set(f.read().split())
    by_name = {}
    for source, desc in zip(swift_ours, ours_dem):
        name = norm(desc, False).replace('.g16_', '.').replace('g16_', '')
        by_name.setdefault(name, []).append(source)
    added = []
    for dest, desc in zip(need, need_dem):
        if dest in done:
            continue
        choices = by_name.get(norm(desc, True), [])
        if len(choices) == 1:
            added.append((choices[0], dest))
        elif choices:
            print('  G_AMBIGUOUS', dest, choices)
    with open(out_alias, 'a') as a, open(out_defined, 'a') as d:
        for source, dest in added:
            a.write(f'{source} {dest}\n')
            d.write(dest + '\n')
            print('  G_alias', source, '->', dest)
    print('G additional aliases:', len(added))

g_pair_remaining()

SUBS.extend([
    ('__C.UITextItem.Content', 'GPTCompat16.CCTextItemContent'),
    ('__C.UITextItemMenuConfiguration.Preview', 'GPTCompat16.CCTextItemPreview'),
    ('__C.PKPaymentRequest.ApplePayLaterAvailability', 'GPTCompat16.CCApplePayLaterAvailability'),
    ('AuthenticationServices.ASAuthorizationPublicKeyCredentialPRFAssertionInput', 'GPTCompat16.CCPRFAssertionInput'),
    ('AuthenticationServices.ASAuthorizationPublicKeyCredentialPRFRegistrationInput', 'GPTCompat16.CCPRFRegistrationInput'),
    ('AuthenticationServices.ASAuthorizationPublicKeyCredentialPRFRegistrationOutput', 'GPTCompat16.CCPRFRegistrationOutput'),
])
g_pair_remaining()

SUBS.extend(('AppIntents.' + n, 'GPTCompat16.CC' + n) for n in (
    'AssistantIntent', 'AssistantEntity', 'AssistantEnum', 'AssistantSchemaIntent',
    'AssistantSchemaEntity', 'AssistantSchemaEnum', 'LiveActivityIntent',
    'AudioRecordingIntent', 'AudioPlaybackIntent', 'ControlConfigurationIntent',
    '_IntentValueRepresentable',
))
SUBS.extend([
    ('AppIntents.ResolverSpecificationBuilder.Specification', 'AppIntents.ResolverSpecificationBuilder.G16Specification'),
    ('.Specification<', '.G16Specification<'),
])
g_pair_remaining()

# Do not substitute Map or MapInteractionModes: both exist on 16.5.
SUBS.extend(('_MapKit_SwiftUI.' + src, 'GPTCompat16.CCMK' + dst) for src, dst in (
    ('MapCameraPosition', 'CameraPosition'), ('MapCameraUpdateContext', 'CameraUpdateContext'),
    ('MapCameraUpdateFrequency', 'CameraUpdateFrequency'), ('MapCameraBounds', 'CameraBounds'),
    ('MapCamera', 'Camera'), ('MapStyle', 'Style'), ('MapPolyline', 'Polyline'),
    ('PointOfInterestCategories', 'PointOfInterestCategories'), ('TupleMapContent', 'Tuple'),
    ('MapContentView', 'ContentView'), ('MapContent', 'Content'), ('Annotation', 'Annotation'),
    ('UserAnnotation', 'UserAnnotation'),
))
SUBS.extend([
    ('Charts.SectorMark', 'GPTCompat16.CCChartSector'),
    ('Charts.AnnotationOverflowResolution', 'GPTCompat16.CCChartOverflow'),
    ('Charts.BuilderTuple', 'GPTCompat16.CCChartTuple'),
])
g_pair_remaining()

# A cross-module ChartContent conformance may only emit Mc. Append a
# separate assembly table in the generated build output for the G shims.
def g_extra_witnesses():
    with open(out_defined) as f:
        done = set(f.read().split())
    extra = []
    for target, desc in zip(need, need_dem):
        if target in done or not target.endswith('WP'):
            continue
        key = norm(desc.replace('protocol witness table for ', 'protocol conformance descriptor for '), True)
        if not key.startswith(('protocol conformance descriptor for GPTCompat16.CCMK',
                               'protocol conformance descriptor for GPTCompat16.CCChart')):
            continue
        matches = [s for s in ours_by_norm.get(key, []) if s.endswith('Mc')]
        if len(matches) == 1:
            extra.append((target, matches[0]))
    if not extra:
        return
    # Extend the existing WitnessFill table before its two null pointers.
    path = os.path.join(os.path.dirname(out_alias), 'wp.s')
    with open(path) as f:
        assembly = f.read()
    end = '    .quad 0\n    .quad 0\n'
    assert assembly.endswith(end)
    with open(path, 'w') as f, open(out_defined, 'a') as d:
        f.write(assembly[:-len(end)])
        for target, mc in extra:
            f.write(f'    .quad "{target}"\n    .quad "{mc}"\n')
        f.write(end)
        for target, mc in extra:
            f.write(f'    .globl "{target}"\n"{target}":\n    .space 512\n')
            d.write(target + '\n')
            print('  G_wp', target, '<-', mc)

g_extra_witnesses()

SUBS.append(('HealthKit.HKElectrocardiogramQueryDescriptor', 'GPTCompat16.CCECGDescriptor'))
g_pair_remaining()

# Claude iOS 18 profile. Apply only to targets still unmatched above.
SUBS.extend([
    ('Foundation.DiscreteFormatStyle', 'GPTCompat16.CCDiscreteFormatStyle'),
    ('Accessibility.AccessibilityNotification.LayoutChanged', 'GPTCompat16.CCLayoutChanged'),
    ('Accessibility.AccessibilityNotification.ScreenChanged', 'GPTCompat16.CCScreenChanged'),
    ('Swift.TaskExecutor', 'GPTCompat16.CCTaskExecutor'),
    ('Swift.UnownedTaskExecutor', 'GPTCompat16.CCUnownedTaskExecutor'),
    ('Synchronization.AtomicRepresentable', 'GPTCompat16.CCAtomicRepresentable'),
    ('Synchronization.AtomicLazyReference', 'GPTCompat16.CCAtomicLazyReference'),
    ('Synchronization.Atomic', 'GPTCompat16.CCAtomicStorage'),
])
g_pair_remaining()

SUBS.extend([
    ('PhotosUI.PHPickerMode', 'GPTCompat16.CCPHPickerMode'),
])
SUBS.extend(('AppIntents.' + n, 'GPTCompat16.CC' + n) for n in (
    'WidgetConfigurationIntent', 'ProgressReportingIntent', 'CustomURLRepresentationParameterConvertible',
    'URLRepresentableEnum', 'EnumURLRepresentation', 'OpenURLIntent',
))
g_pair_remaining()

SUBS.append(('__C.AVCaptureEvent)', 'GPTCompat16.CCCaptureEvent)'))
g_pair_remaining()

# Claude's 16.2 floor. Keep these after all previous mappings.
SUBS.extend(('_AuthenticationServices_SwiftUI.' + name, 'GPTCompat16.CC' + name)
            for name in ('WebAuthenticationSession', 'ASAuthorizationResult', 'AuthorizationController'))
MODS = MODS[:-1] + '|Vision|ActivityKit|CryptoKit|XPC|Network)'
if __name__ == '__main__':
    from claude_aliases import add_claude_aliases
else:
    from tools.claude_aliases import add_claude_aliases
add_claude_aliases(SUBS, g_pair_remaining)
