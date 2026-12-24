#!/usr/bin/env python3
"""Pair our exported Swift symbols with the original iOS 17/18 names the app imports, for ld -alias_list.

usage: aliases.py <dylib_without_stubs> <out_alias_list> <out_defined_list> report1 [report2 ...]
  targets = F/A/D lines of data/report_*.txt
  ours    = Swift exports of the pass-0 dylib, demangled
  Both demangled strings are normalised (SUBS: original type -> our CC type, drop "(extension in X):",
  conformance module " in X") and paired 1:1.
  out_defined_list = every target now provided (exported directly or via alias) -> gen_stubs skips them.
"""
import re, subprocess, sys

dylib, out_alias, out_defined, reports = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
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
    ('__C.OS_dispatch_queue_serial.Attributes', 'GPTCompat16.CCSerialQueueAttributes'),
    ('SwiftUI.Bindable', 'GPTCompat16.CCBindable'),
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
MODS = r'(WidgetKit|FinanceKit|MarketplaceKit|SwiftUI|UIKit|DeveloperToolsSupport|Dispatch|Foundation|_Concurrency|Swift|Observation|AppIntents|WidgetKit|Charts|StoreKit|MapKit|_MapKit_SwiftUI|CoreTransferable|Symbols|Accessibility|GPTCompat16Conf|GPTCompat16)'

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
    ('Swift.RangeSet', 'GPTCompat16.CCRangeSet'),
    ('Foundation.Date.AnchoredRelativeFormatStyle', 'GPTCompat16.CCAnchoredRelativeFormatStyle'),
    ('Foundation.Date.FormatStyle.Attributed', 'GPTCompat16.CCAttributedDateStyle'),
    ('Foundation.AttributeScopes.AccessibilityAttributes.AnnouncementPriorityAttribute',
     'GPTCompat16.CCAnnouncementPriorityAttribute'),
])
MODS = MODS[:-1] + '|AuthenticationServices|HealthKit|PassKit)'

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
