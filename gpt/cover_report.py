"""Generate COVER.md and the symbol-level audit from the local scanner and host results.
Run from the repository root. See COVER.md for inputs and limits.
"""
from collections import Counter, defaultdict
from pathlib import Path
import csv
import json
import re

data = json.loads(Path('.ci/local/sites.json').read_text())
symbols = sorted(set().union(*data.values()))
results = Path('.ci/results')
profile = Path('apps/chatgpt342/data')
strength = defaultdict(set)
for p in profile.glob('genuine_*.tsv'):
    for line in p.read_text().splitlines():
        if line:
            strength[line.split('\t')[-1]].add(line[0])

alias = {}
for p in sorted(results.glob('cover*/**/cover_index.tsv')):
    for s, sdk, actual in csv.reader(p.open(encoding='utf8'), delimiter='\t'):
        if s in alias and alias[s][1] != 'NULL' and actual == 'NULL':
            raise ValueError(f'Lost export {s} in {p}')
        alias[s] = (sdk, actual)

# Source locations are looked up, never assigned by line number. Swift UI
# overloads with the same spelling are distinguished by their argument labels.
src = {p.stem: p.read_text(encoding='utf8') for p in sorted(Path('shim').glob('*.swift'))
       if not p.name.startswith('T_')}
src['conf/Conformances'] = Path('shim/conf/Conformances.swift').read_text(encoding='utf8')
decls = defaultdict(list)
for file, text in src.items():
    for match in re.finditer(r'\b(?:struct|class|enum|protocol|func|var|subscript)\s+(\w+)', text):
        token = match[1]
        if '//' in text[text.rfind('\n', 0, match.start())+1:match.start()]:
            continue
        decls[token].append((file, match.start()))


def locate(token, file='', pick=0):
    hits = [(f, a) for f, a in decls[token] if not file or f == file]
    if not hits:
        return ('?', 0)
    return hits[pick if pick < len(hits) else 0]


def find(file, pattern):
    m = re.search(pattern, src[file])
    return (file, m.start()) if m else ('?', 0)


def name_at(loc):
    file, a = loc
    return file+'.swift:'+str(src[file].count('\n', 0, a)+1) if file in src else '—'


# Group a nominal type with its inlined initializers, metadata and witnesses.
# Keep distinct view-returning overloads, including opaque result descriptors.
nominals = """LazyState Bindable TabContent TabContentBuilder _TupleTabContent DefaultTabLabel
Section Subview SubviewsCollection SubviewsCollectionSlice GroupElementsOfContent GroupSectionsOfContent
StrokeShapeView StrokeBorderShapeView ContentUnavailableView PlaceholderContentView
SafeAreaPaddingModifier _LayoutDirectionBehaviorEffect _ValueTransactionModifier _GeometryGroupEffect
_TextRendererViewModifier _ContainerValueWritingModifier LimitedAvailabilityToolbarContent
LinkShapeStyle PlaceholderTextShapeStyle FillShapeStyle HierarchicalShapeStyleModifier PlainTextEditorStyle
_ShapeSubtraction IsSelectionEnabledTraitKey ListSectionSpacingTraitKey UITraitBridgedEnvironmentKey
UIGestureRecognizerRepresentable PagingScrollTargetBehavior ViewAlignedScrollTargetBehavior
EmptyVisualEffect ContainerValueKey TransactionKey""".split()
names = {n: 'CC'+n for n in nominals}
names.update({'TabBarOnlyC9ViewStyle': 'CCTabBarOnlyTabViewStyle', 'Tab': 'CCTab'})
for t in decls:
    if t.startswith('CCUITrait') and 'CCUITraitDefinition' in src[decls[t][0][0]][decls[t][0][1]:][:100]:
        names[t[2:]] = t
special = {
    'fontDesign': 'g16_fontDesign', 'scrollBounceBehavior': 'g16_scrollBounceBehavior',
    **{n: 'g16_'+n for n in ['presentationBackground', 'presentationCornerRadius',
                            'presentationContentInteraction', 'presentationBackgroundInteraction',
                            'presentationCompactAdaptation', 'menuActionDismissBehavior']}
}
overloads = {
    'sensoryFeedback': [('15sensoryFeedback7trigger', 'closure', 2), ('9condition', 'condition', 1), ('', 'trigger', 0)],
    'onKeyPress': [('4keys','keys',2), ('6phases','phases',4), ('','key',0)],
    'popover': [('4item','item',1), ('','isPresented',0)],
    'onChange': [('Sbyyct','zero',1), ('','pair',0)],
    'onScrollPhaseChange': [('Context','context',0), ('','pair',1)],
    'containerRelativeFrame': [('5count','count',2), ('9alignment_','closure',1), ('','axes',0)],
    'contentMargins': [('Insets', 'insets',0), ('','length',1)],
    'scrollPosition': [('2id','id',1), ('','position',0)],
    'defaultScrollAnchor': [('3for','role',0), ('','anchor',1)],
    'presentationCompactAdaptation': [('10horizontal', 'axes',1), ('','one',0)],
    'matchedTransitionSource': [('13configuration','config',1), ('','id',0)],
    'typesettingLanguage': [('10Foundation','locale',0), ('','explicit',1)],
    'keyframeAnimator': [('9repeating','loop',1), ('','trigger',0)],
}


def classify(symbol):
    s = symbol.removeprefix('_$s7SwiftUI')
    if s.startswith('4ViewP') or s.startswith('15ModifiedContentV'):
        prefix = 'ModifiedContent' if s.startswith('15') else 'View'
        if 'MapKit' in s:
            name = 'mapStyle' if 'mapStyle' in s else 'onMapCameraChange'
        else:
            hit = re.search(r'E(\d+)([a-zA-Z]+)', s)
            if not hit:
                return
            name = hit[2][:int(hit[1])]
        label, pick, file = '', 0, ''
        if name in overloads:
            _, label, pick = next(t for t in overloads[name] if t[0] in s)
        if name in ('accessibilityLabel', 'accessibilityValue', 'accessibilityHint'):
            label = 'builder' if '7content' in s else ('string' if 'SyRd' in s else 'text')
            if prefix == 'ModifiedContent':
                file = 'UI342' if name == 'accessibilityHint' else 'SwiftUIView'
                pick = 2 if name == 'accessibilityLabel' else 2 + int(label == 'string')
            else:
                file = 'Animation17' if label == 'builder' else 'SwiftUIView'
                pick = int(label == 'string' and name != 'accessibilityHint')
        if name in ('environment','animation','transaction','gesture','typesettingLanguage','transition'):
            file = {'environment':'SwiftUIObs','gesture':'GestureRepresentable','typesettingLanguage':'Misc17'}.get(name,'Animation17')
        key = prefix+'.'+name+('.'+label if label else '')
        if name == 'animation':
            return key, find(file, 'func animation<V: View>')
        if name in ('coordinateSpace','listSectionSpacing'):
            return key, find('CoordinateSpaces' if name == 'coordinateSpace' else 'Misc17', 'func '+name)
        if name == 'popover':
            file = 'SwiftUIView'
        return key, locate(special.get(name, name), file, pick)
    if s.startswith('11EnvironmentV'):
        optional = 'SgG' in s
        return ('Environment.optional' if optional else 'Environment.required',
                find('SwiftUIObs', r'public init<T>\(_ objectType' if optional else r'public init\(_ objectType'))
    if s.startswith('17EnvironmentValuesV'):
        if 'UITra' in s:
            return 'EnvironmentValues.bridged', find('SwiftUIScene', r'public subscript<K>')
        match = re.search('V(?:AAE)?([0-9]+)([a-zA-Z]+)', s)
        if match:
            n = match[2][:int(match[1])]
            return 'EnvironmentValues.'+n, locate(n, 'SwiftUIObs' if n in ('appearsActive','accessibilityPlayAnimatedImages') else 'Misc17')
    if s.startswith('16KeyframeAnimatorV'):
        if 'trigger' in s or 'repeating' in s:
            repeat = 'repeating' in s
            return ('KeyframeAnimator.loop' if repeat else 'KeyframeAnimator.trigger',
                    find('Keyframes17', r'public init\(initialValue: Value, '+('repeating' if repeat else 'trigger')))
        return 'KeyframeAnimator', locate('CCKeyframeAnimator')
    if s.startswith('17ButtonBorderShape') and s.endswith('Mc'):
        return 'ButtonBorderShape.Shape', find('conf/Conformances', 'extension ButtonBorderShape: Shape')
    if s.startswith('3TabV') and '5value' in s:
        label = 'systemImage' in s
        return ('Tab.label' if label else 'Tab.value', find('Tabs18', r'public init.*systemImage' if label else r'public init\(value:'))
    if s.startswith('22ContentUnavailableViewV') and 'Search' in s:
        return 'ContentUnavailableView.search', find('Misc17', 'public static func search')
    if s.startswith('24SearchUnavailableContentV'):
        key = next(k for k in ['Label', 'Description', 'Actions'] if k in s)
        return 'SearchUnavailableContent.'+key, locate(key, 'Misc17')
    if s.startswith('7ForEachV') and 'TabContent' in s:
        return 'ForEach.TabContent', find('Tabs18', 'extension ForEach')
    if s.startswith(('7ForEachV', '5GroupV')):
        owner = 'Group' if s.startswith('5') else 'ForEach'
        if 'MapKit' in s:
            return 'ForEach.map', find('G_MapView', 'extension ForEach')
        sections = 'sections' if 'sections' in s else 'subviews'
        file = 'UI342' if owner == 'Group' and sections == 'sections' else 'Containers17'
        if owner == 'ForEach':
            return owner+'.'+sections, find(file, r'public init<V: View>\('+sections+' ')
        return owner+'.'+sections, find(file, r'public init[^{]*\('+sections+r' ')
    if s.startswith('5ColorV'):
        if 'Resource' in s:
            return 'Color.resource', find('SwiftUIScene', r'public init\(_ resource: CCColorResource')
        if 'ShapeStyle' in s:
            return 'Color.style', locate('cc_Color_init_resolvableStyle')
        if 'VyA2C8Resolved' in s:
            return 'Color.resolved', find('Animation17', r'public init\(_ \w+: CCColorResolved')
        if '3mix' in s:
            return 'Color.mix', locate('mix')
    if s.startswith('5ShapeP') and '4size' in s:
        width = '5width' in s
        return ('Shape.size.width' if width else 'Shape.size.size', find('UI342' if width else 'Tabs18', r'func size\('))
    if s.startswith('7TabViewV'):
        return 'TabView.selection', find('Tabs18','extension TabView')
    if s.startswith('4TextV') and 'LayoutKey' not in s:
        if 'foregroundStyle' in s:
            return 'Text.foregroundStyle', locate('foregroundStyle','Animation17')
        if 'typesettingLanguage' in s:
            return 'Text.typesettingLanguage', locate('typesettingLanguage','Misc17',2)
    if 'UIGestureRecognizer' in symbol and 'Representable' in symbol:
        return 'UIGestureRecognizerRepresentable', locate('CCUIGestureRecognizerRepresentable')
    if '7SwiftUI10TabContent' in symbol:
        return 'TabContent', locate('CCTabContent')
    if s.startswith('10TransitionP') and '5apply' in s:
        return 'Transition.apply', locate('apply','Animation17')
    if '5UIKit17UITraitDefinition' in symbol:
        return 'UITraitDefinition', locate('CCUITraitDefinition')
    if '7SwiftUI09ContainerA3Key' in symbol or s.startswith('15ContainerValuesVy5Value'):
        return 'ContainerValueKey', locate('CCContainerValueKey')
    if s.startswith('11TransactionVy5Value'):
        return 'TransactionKey', locate('CCTransactionKey')
    if s.startswith('17ContainerValueKeyMp'):
        return 'ContainerValueKey', locate('CCContainerValueKey')
    if '7SwiftUI14TransactionKey' in symbol:
        return 'TransactionKey', locate('CCTransactionKey')
    if s.startswith('_$s5UIKit') and 'UITrait' in s:
        s = s[9:]
    for root, token in names.items():
        if re.match(r'\d+'+root+'(?:[VPCO]|Mp)', s):
            return token[2:], locate(token, pick=-1 if token == 'CCLazyState' else 0)
    for prefix, label, token, file in [
            ('13PhaseAnimator', 'PhaseAnimator', 'CCPhaseAnimator','Keyframes17'),
            ('9TextField', 'TextField.selection', r'public init<S: StringProtocol>\(_ title:', 'Misc17'),
            ('4TextV9LayoutKey','Text.LayoutKey','CCTextLayoutKey','UI342'),
            ('5ImageVy','Image.resource',r'public init\(_ resource: CCImageResource','SwiftUIScene'),
            ('11WindowGroup','WindowGroup.lazyContent',r'public init\(id: String','SwiftUIScene'),
            ('6LayoutP','Layout._makeLayoutView','g16__makeLayoutView','G_Layout'),
            ('19UIViewRepresentable','UIViewRepresentable._layoutOptions','func g16__layoutOptions','G_Layout'),
            ('29UIViewControllerRepresentable','UIViewControllerRepresentable._layoutOptions','func g16__layoutOptions.{0,30}UIViewControllerType','G_Layout'),
            ('26UIViewRepresentableContext','UIViewRepresentable.animate','extension UIViewRepresentableContext','Animation17'),
            ('36UIViewControllerRepresentableContext','UIViewControllerRepresentable.animate','extension UIViewControllerRepresentableContext','Animation17'),
            ('5ShapePA2A012ButtonBorder','Shape.buttonBorder','g16ButtonBorder','G_ButtonBorder'),
            ('17ButtonBorderShape','ButtonBorderShape.circle','g16_circle','OS16Presentation'),
            ('_$s15_MapKit_SwiftUI0A0V','Map.position','public init<S: Hashable','G_MapView'),
            ('_$s15_MapKit_SwiftUI0A11ContentView','MapContentView','CCMKContentView','G_MapView'),
            ('_$s15_MapKit_SwiftUI0A5Style','MapStyle','CCMKStyle','G_MapCamera')]:
        if s.startswith(prefix):
            return label, find(file, token)

groups = defaultdict(list)
locations = {}
weak = []
for s in symbols:
    if (s not in alias or alias[s][1] == 'NULL') and ('SwiftUI' in s or 'ViewStyle' in s or 'UITrait' in s):
        weak.append(s)
        continue
    row = classify(s)
    if row:
        key, loc = row
        groups[key].append(s)
        locations[key] = loc

# Evidence links describe the subtree the assertion actually reaches. A type
# dump, ABI match or a test name in a run request alone is not a rendering.
prior = {
    'space16': """LazyState Section Tab Tab.value TabBarOnlyTabViewStyle TabContent TabContentBuilder
        ForEach.TabContent TabView.selection ContentUnavailableView StrokeShapeView StrokeBorderShapeView
        _LayoutDirectionBehaviorEffect View.onChange.pair View.scrollPosition.position View.scrollBounceBehavior
        View.onScrollVisibilityChange View.searchable View.toolbarVisibility View.toolbar
        View.contentMargins.length View.accessibilityValue.text Text.foregroundStyle""",
    'spacegraph': 'Layout._makeLayoutView EmptyVisualEffect',
    'library16': """Bindable ButtonBorderShape.circle Group.subviews GroupElementsOfContent Subview
        SubviewsCollection SubviewsCollectionSlice View.scrollTargetLayout View.scrollClipDisabled
        View.scrollPosition.id View.scrollTargetBehavior ViewAlignedScrollTargetBehavior
        View.onScrollPhaseChange.pair View.onScrollGeometryChange View.containerRelativeFrame.axes
        LimitedAvailabilityToolbarContent View.toolbarTitleDisplayMode ContentUnavailableView.search
        SearchUnavailableContent.Actions SearchUnavailableContent.Description SearchUnavailableContent.Label
        View.navigationTransition View.matchedTransitionSource.id View.navigationDestination
        View.presentationBackground View.presentationContentInteraction View.presentationBackgroundInteraction
        View.presentationCornerRadius View.presentationCompactAdaptation.one""",
    'tabs': 'Tab.label DefaultTabLabel _TupleTabContent',
    'modifiers': '_ValueTransactionModifier _ContainerValueWritingModifier ContainerValueKey',
    'containerrows': 'ForEach.sections ForEach.subviews',
    'onchange17': 'View.onChange.zero',
    'scroll': 'View.defaultScrollAnchor.anchor',
    'targets': 'View.onScrollTargetVisibilityChange',
    'style16': 'Color.style',
    'border': 'ButtonBorderShape.Shape',
    'listspacing': 'View.listSectionSpacing ListSectionSpacingTraitKey',
    'ui342': 'Group.sections GroupSectionsOfContent',
    'gesturelocation': 'View.gesture UIGestureRecognizerRepresentable',
}
# Each case must have all five assertions in a real fixture report before
# it is credited, even if another case in the same process finished.
cases = {
    'window': 'WindowGroup.lazyContent',
    'lazyScroll': """LazyState View.scrollPosition.position View.scrollPosition.id View.scrollClipDisabled
        View.containerRelativeFrame.axes View.scrollTargetLayout View.onScrollVisibilityChange
        View.scrollBounceBehavior View.contentMargins.length View.onScrollPhaseChange.pair View.onScrollGeometryChange""",
    'pages': """Tab Tab.value TabBarOnlyTabViewStyle TabContent TabContentBuilder
        ForEach.TabContent TabView.selection View.toolbarVisibility""",
    'tabTuple': 'Tab.label DefaultTabLabel _TupleTabContent',
    'groups': 'Group.subviews GroupElementsOfContent Subview SubviewsCollection SubviewsCollectionSlice',
    'eachRow': 'ForEach.subviews',
    'eachSection': 'ForEach.sections Section',
    'containerKey': 'ContainerValueKey _ContainerValueWritingModifier',
    'stroke': 'StrokeBorderShapeView StrokeShapeView _LayoutDirectionBehaviorEffect',
    'styleColor': 'Color.style',
    'events': 'View.onChange.pair View.onChange.zero',
    'directory': 'View.searchable View.navigationDestination',
    'policy': """View.presentationBackground View.presentationCornerRadius View.presentationContentInteraction
        View.presentationBackgroundInteraction View.presentationCompactAdaptation.one""",
    'sdkEnvironment': 'View.environment',
    'inputs': 'Layout._makeLayoutView EmptyVisualEffect PagingScrollTargetBehavior ViewAlignedScrollTargetBehavior',
    'visual': 'View.visualEffect',
    'scrollEffect': 'View.scrollTransition',
    'paging': 'View.scrollTargetBehavior View.onScrollPhaseChange.context View.onScrollTargetVisibilityChange',
    'insets': 'View.contentMargins.insets View.scrollIndicatorsFlash',
    'anchor': 'View.defaultScrollAnchor.role View.defaultScrollAnchor.anchor',
    'geometry': 'View.onGeometryChange',
    'relativeClosure': 'View.containerRelativeFrame.closure',
    'relativeCount': 'View.containerRelativeFrame.count',
    'transition': 'Transition.apply',
    'map': 'Map.position MapContentView MapStyle View.mapStyle View.onMapCameraChange ForEach.map',
    'platform': """UIViewRepresentable._layoutOptions UIViewRepresentable.animate UITraitDefinition
        UITraitDisplayScale UITraitUserInterfaceStyle UITraitPreferredContentSizeCategory
        UITraitUserInterfaceLevel UITraitVerticalSizeClass UITraitHorizontalSizeClass UITraitUserInterfaceIdiom
        UITraitAccessibilityContrast UITraitDisplayGamut UITraitLayoutDirection""",
    'controller': 'UIViewControllerRepresentable._layoutOptions UIViewControllerRepresentable.animate',
    'values': """UITraitBridgedEnvironmentKey EnvironmentValues.bridged EnvironmentValues.appearsActive
        EnvironmentValues.overlayArrangementZIndex EnvironmentValues.splitArrangementAxis
        EnvironmentValues.navigationIndicatorVisibility EnvironmentValues.allowedDynamicRange
        EnvironmentValues.listSectionSpacing EnvironmentValues.backgroundProminence EnvironmentValues.accessibilityPlayAnimatedImages""",
    'txn': 'TransactionKey _ValueTransactionModifier',
    'placeholder': 'PlaceholderTextShapeStyle',
    'borderShape': 'Shape.buttonBorder ButtonBorderShape.Shape',
    'menu': 'View.menuActionDismissBehavior',
    'spacing': 'View.listSectionSpacing ListSectionSpacingTraitKey',
    'groupSections': 'Group.sections GroupSectionsOfContent',
    'environment': 'Environment.optional Environment.required Bindable',
    'hierarchy': 'FillShapeStyle HierarchicalShapeStyleModifier Text.foregroundStyle',
    'link': 'LinkShapeStyle',
    'renderer': '_TextRendererViewModifier Text.LayoutKey',
    'safeArea': 'SafeAreaPaddingModifier _GeometryGroupEffect',
    'transaction': 'View.transaction PlaceholderContentView',
    'animation': 'View.animation',
    'subtraction': '_ShapeSubtraction',
    'sized': 'Shape.size.size Shape.size.width',
    'selectionTrait': 'IsSelectionEnabledTraitKey View.labelsVisibility',
    'phase': 'PhaseAnimator',
    'phaseModifier': 'View.phaseAnimator',
    'keyTrigger': 'KeyframeAnimator.trigger KeyframeAnimator',
    'keyRepeat': 'KeyframeAnimator.loop',
    'keyModifier': 'View.keyframeAnimator.trigger',
    'keyLoop': 'View.keyframeAnimator.loop',
    'field': 'TextField.selection',
    'editor': 'PlainTextEditorStyle View.textEditorStyle',
    'key': 'View.onKeyPress.key',
    'keys': 'View.onKeyPress.keys',
    'phases': 'View.onKeyPress.phases View.focusEffectDisabled',
    'hover': 'View.hoverEffect',
    'continuous': 'View.onContinuousHover',
    'tap': 'View.onTapGesture View.coordinateSpace',
    'hold': 'View.gesture UIGestureRecognizerRepresentable',
    'feedback': 'View.sensoryFeedback.trigger',
    'feedbackIf': 'View.sensoryFeedback.condition',
    'feedbackChoice': 'View.sensoryFeedback.closure',
    'export': 'View.fileExporter',
    'popover': 'View.popover.isPresented',
    'popoverItem': 'View.popover.item',
    'zoom': 'View.matchedTransitionSource.id View.matchedTransitionSource.config View.navigationTransition',
    'chrome': 'View.containerBackground View.toolbarTitleDisplayMode View.toolbar View.toolbarBackgroundVisibility',
    'sizing': 'View.presentationSizing',
    'sheetAxes': 'View.presentationCompactAdaptation.axes',
    'empty': 'ContentUnavailableView',
    'searchEmpty': 'ContentUnavailableView.search SearchUnavailableContent.Actions SearchUnavailableContent.Description SearchUnavailableContent.Label',
    'tabsToolbar': 'LimitedAvailabilityToolbarContent ButtonBorderShape.circle',
    'locale': 'Text.typesettingLanguage View.typesettingLanguage.locale',
    'typeset': 'View.typesettingLanguage.explicit',
    'font': 'View.fontDesign',
    'a11yLabel': 'View.accessibilityLabel.text View.accessibilityLabel.string View.accessibilityLabel.builder',
    'a11yValue': 'View.accessibilityValue.text View.accessibilityValue.string View.accessibilityHint.string',
    'a11yAttached': 'ModifiedContent.accessibilityHint.string ModifiedContent.accessibilityLabel.string ModifiedContent.accessibilityValue.string ModifiedContent.accessibilityValue.text',
    'a11yFlags': 'View.accessibilityHidden View.accessibilityIdentifier',
    'resourceImage': 'Image.resource',
    'resourceColor': 'Color.resource',
    'mix': 'Color.mix',
    'resolved': 'Color.resolved',
    'shader': 'View.colorEffect',
}


# Before JOB COVER. Older names must have explicit, cited execution evidence.
# A red search assertion is retained in STATUS even if another run is green.
history = {'space16':'52115880349', 'library16':'52115880349',
           'gesturelocation':'133_fixtures (gpt/STATUS.md)', 'containerrows':'136_binding (gpt/STATUS.md)'}
executed = dict(history)
current = defaultdict(dict)
for status in sorted(results.glob('cover*/status.json')):
    run = json.loads(status.read_text(encoding='utf8'))
    if run.get('state') != 'completed':
        continue
    for test in status.parent.glob('sim-result/**/selftest_*.txt'):
        name = test.stem[9:]
        text = test.read_text(encoding='utf8', errors='ignore')
        if not re.search(r'\bDONE '+re.escape(name)+r' pass=[1-9]\d* fail=0\b', text):
            continue
        if name in prior:
            executed[name] = str(run['run_id'])
        if not name.startswith('cover'):
            continue
        runtime = re.search(r'iOS (16\.\d+)', (test.parent/'runtime.txt').read_text())[1]
        for case in cases:
            if all('PASS '+case+'.'+str(i)+' ' in text for i in range(5)):
                current[case][runtime] = (name, str(run['run_id']))
before = {k: t for t, ks in prior.items() if t in executed for k in ks.split()}
after = {k: t for t, ks in cases.items() for k in ks.split()}
assert set(after) == groups.keys(), set(after)^groups.keys()
assert not set(before)-groups.keys(), set(before)-groups.keys()
runtimes = ['16.1','16.2','16.4']
checked = {k for k, case in after.items() if all(v in current[case] for v in runtimes)}
structural = {'ForEach.map'}
full = checked - structural

# Inspect the declaration plus its implementation. A few adapters delegate
# hazardous work to a helper or protocol default outside that declaration.
helper = {
    'Environment.required': ('SwiftUIObs','public subscript<T: AnyObject>(ccObs key:'),
    'MapContentView': ('G_MapView','public init<S: Hashable'),
    'TabContent': ('Tabs18','extension Never:'),
    'ForEach.TabContent': ('Tabs18','extension ForEach:'),
    'WindowGroup.lazyContent': ('SwiftUIScene','final class CCLazyWindowContent'),
    'View.scrollTargetBehavior': ('Scroll','public protocol CCScrollTargetBehavior'),
    'View.visualEffect': ('Scroll','extension CCVisualEffect {'),
    'View.scrollTransition': ('Scroll','extension CCVisualEffect {'),
    'EmptyVisualEffect': ('Scroll','extension CCVisualEffect {'),
}
def block(f, a):
    text = src[f]
    start = text.find('{', a)
    depth = 0
    for p in range(start, len(text)):
        depth += (text[p]=='{')-(text[p]=='}')
        if not depth:
            return text[a:p+1]
    return text[a:a+300]

def risk(key):
    f, a = locations[key]
    if f not in src:
        raise ValueError(key)
    body = block(f,a)
    if key in helper:
        owner, token = helper[key]
        if token in src[owner]:
            body += '\n'+block(owner,src[owner].index(token))
    body = re.sub('//.*','',body)
    tags = []
    for pattern, label in [(r'\b(?:ccFatalAPI|fatalError|preconditionFailure|assertionFailure|precondition)\(', 'trap'),
                           (r'(?:_make(?:ViewList|View|LayoutView|VisualEffect|Inputs|Property))\b','图入口'),
                           (r'unsafeBitCast|assumingMemoryBound|unsafeDowncast|load\(as:|withUnsafe','重解释'),
                           (r'[\w)\]]!([^=]|$)|as!','强解包'),
                           (r'MemoryLayout|fieldOffset|Mirror\(reflecting:','布局')]:
        if re.search(pattern, body):
            tags.append(label)
    if '@frozen' in src[f][max(0,a-72):a].split('}')[-1] or key in ('Section','Tab','View.listSectionSpacing','ButtonBorderShape.Shape','Map.position','Shape.buttonBorder','TabBarOnlyTabViewStyle','_TupleTabContent','LazyState'):
        tags.append('布局')
    if key in ('Subview','SubviewsCollection','SubviewsCollectionSlice'):
        tags.append('下标')
    return list(dict.fromkeys(tags))

def module(s):
    return s.split('.')[0] if s != '?' else '?'

def stat(key):
    calls = loads = records = 0
    evidence = []
    mod = Counter()
    refmod = Counter()
    images = []
    for tag, image in data.items():
        for s in groups[key]:
            if s not in image:
                continue
            images.append(tag)
            for kind, hits in image[s].items():
                if kind=='call':
                    calls += len(hits)
                elif kind in ('add','ldr'):
                    loads += len(hits)
                else:
                    records += len(hits)
                for pc, names, origin in hits:
                    rank = {'call':0,'body':1,'field':2,'witness':3,'descriptor':5}.get(kind,4)
                    evidence.append((rank, names=='?', tag, pc, origin, kind, names))
                    bucket = mod if kind == 'call' else refmod
                    if kind == 'descriptor':
                        continue
                    for n in sorted(set(module(t) for t in names.split(','))):
                        bucket[n] += 1
    owner = mod if mod else refmod
    if mod and not set(mod)-{'?'} and set(refmod)-{'?'}:
        owner = Counter({'引用 '+n: v for n,v in refmod.items() if n!='?'})
        owner['?'] += mod['?']
    details = ' '.join(n+'×'+str(v) for n,v in owner.most_common())
    shortlist = [n for n,v in owner.most_common() if n!='?']
    shown = '、'.join(shortlist[:3]) or '?'
    if len(shortlist)>3:
        shown += ' 等'+str(len(shortlist))
    if '?' in owner and shortlist:
        shown += ' +?'
    sample = ''
    if evidence:
        _, _, tag, pc, origin, kind, names = min(evidence)
        sample = f'{tag}+{pc:x}' if kind=='call' else f'{tag} {kind}+{origin if kind in ("body","field","assoc") else pc:x}'
    tags = risk(key)
    tier = 3 if set(tags)&{'trap','重解释','图入口'} else 2 if tags else 1
    return (calls, loads, records, ','.join(dict.fromkeys(images)), details, shown, sample, tier, tags)

stats = {k:stat(k) for k in groups}
ordered = sorted(groups, key=lambda k:(k in before, -stats[k][7], -stats[k][0], -stats[k][2], k))
out = []
add = out.append
add('# ChatGPT 342 · iOS 16 兼容层首帧覆盖\n')
add(f'共 **{len(groups)}** 个目标（{sum(map(len,groups.values()))} 个导入符号），已有执行证据 **{len(before)}** 个。'
    f'新增独立宿主三版本五步均通过 **{len(full-set(before))}** 个，合计 **{len(set(before)|full)}** 个。'
    f'不计入分组的界面相关 NULL 符号另列 **{len(weak)}** 个。'
    '首表按初始缺口排列。同一风险级别内先看直接调用多的目标，再看类型引用数。')
add(f'\n五步复测三版本均通过 **{len(full)}** 个渲染目标，另有 **{len(checked & structural)}** 个非视图构造目标。'
    '各用例对应的类型记录、见证或调用位置见 [泛型样本](cover_shapes.tsv)。'
    '验证范围与系统对照见 [用例说明](COVER_cases.md)。')
add('\n调用、取址、类型为静态计数。路径相对 shim/。~ 表示由调用者推得的候选，^ 表示前后两个已标记函数同模块的区间推测，~^ 表示直接调用者所在区间一致，? 表示未归属。'
    '无直接调用时列出引用模块。只有间接证据时标“引用”。完整名称和模块计数见 [导入明细](cover_imports.tsv)，每个直接调用点见 [调用清单](cover_calls.tsv)。')
for existing in (False,True):
    add('\n## '+('已有执行证据' if existing else '开始时没有已核实的渲染测试')+'\n')
    add('|目标|实现|调用 / 取址 / 类型|镜像和样例偏移|模块|风险|既有测试|新用例及通过版本|')
    add('|---|---|---:|---|---|---|---|---|')
    for k in ordered:
        if (k in before) != existing:
            continue
        calls,loads,refs,images,details,shown,sample,tier,tags = stats[k]
        case = after.get(k,'')
        suffix = ' '.join(v for v in runtimes if v in current.get(case,{}))
        if case:
            suffix = case+' '+(suffix or '待验')
        if k in structural:
            suffix += '（仅构造）'
        add(f'|{k}|{name_at(locations[k])}|{calls} / {loads} / {refs}|{sample or images}|{shown}|{"、".join(tags) or "常规"}|{before.get(k,"—")}|{suffix or "—"}|')
with Path('gpt/cover_calls.tsv').open('w', encoding='utf8', newline='') as stream:
    calls = csv.writer(stream, delimiter='\t',lineterminator='\n')
    calls.writerow('target image call function candidates symbol'.split())
    counts = Counter()
    for key in ordered:
        for s in groups[key]:
            for tag, image in data.items():
                for pc, names, fn in image.get(s,{}).get('call',[]):
                    calls.writerow([key,tag,hex(pc),hex(fn),names,s])
                    source = next((p for p in ('?', '~^', '~', '^') if names.startswith(p)), 'typed')
                    counts[source]+=1
assert sum(counts.values()) == sum(v[0] for v in stats.values())
add(f'\n共 {sum(counts.values()):,} 个直接调用点。已标记函数 {counts["typed"]:,} 个，'
    f'调用或取址候选 {counts["~"]:,} 个，区间候选 {counts["^"]:,} 个，'
    f'调用者区间候选 {counts["~^"]:,} 个，未归属 {counts["?"]:,} 个。')
add('\n## 已执行的既有宿主测试\n')
for t in sorted(set(before.values())):
    add(f'* {t} — {executed[t]}')
add('\n## 新用例的运行记录\n')
add('|用例|独立宿主|16.1|16.2|16.4|\n|---|---|---|---|---|')
for case in cases:
    names = {name for name, run in current.get(case,{}).values()}
    ids = [current.get(case,{}).get(v,('','—'))[1] for v in runtimes]
    add('|'+case+'|'+(','.join(sorted(names)) or '待验')+'|'+'|'.join(ids)+'|')

add("""
## 统计口径与复查方法

在项目根目录使用带 numpy 的 Python 3.12，预先创建 .ci/local。将下面的 ChatGPT.app 替换为本地应用目录。

```text
python gpt/cover_scan.py ChatGPT.app .ci/local/sites.json
python gpt/cover_report.py
python gpt/cover_shapes.py ChatGPT.app
python gpt/cover_runs.py
```

扫描只读镜像，报告依赖本机 .ci/results 的别名表和宿主结果，执行账本还需 .ci/requests/taken。
cover01 保留初始索引，cover16 起新增可用性保护的弱函数核对。仅有公开源码时无法重新生成执行证据。
主表取 genuine、relocated 两份清单的并集，再与各自 report 的 F/A/D 取交集。系统重定位没有进入本轮兼容库交集。另扫描 genuine 中指向兼容库的界面弱函数，按实际导出表分列。
同一类型的元数据、访问器、构造及见证归到该类型，返回不同结构或参数不同的 View 重载单列，opaque 描述符合入对应方法。
同时保留环境值、UIKit 特征键、容器与事务键的读写、布局和图入口。仅作为参数的数值、动画曲线、手势值、ChartContent、非视图 MapContent 等不单列。
NULL 是构建索引没有导出的槽，包括弱描述符和经可用性保护的弱函数，不尝试执行。它们在导入明细中单列，不能算通过。

调用为 __text 中到导入桩的 B/BL 指令数，包括尾调用。遇到单条 B 指令组成的跳板，改计上游 B/BL，跳板本身不计入。取址为相邻且寄存器匹配的 ADRP+LDR/ADD。
类型列按 Body、关联类型、字段、见证与环境键路径引用的出现次数计，同一类型字符串可以有多个使用者。
对符号引用解相对指针和绑定，按 Swift 名义类型父链求模块。按 LC_FUNCTION_STARTS 归并函数，
从已知类型访问器与见证经至多四级调用推断候选，同时纳入显式取函数地址和键路径访问器。共享入口可对应多个模块，模块次数不能相加。
未覆盖动态调用、非相邻寻址及所有间接跳转。编译器合并函数和版本分支会影响可达性。
风险取实现和已知辅助入口内的图操作、强制转换、解包、布局、陷阱与下标，命中不等于发生故障。
FIN 没有落入本表的渲染目标。splitArrangementAxis 找到键路径描述符，但没有定位到直接代码引用，未推断调用模块。

旧测试只认已执行且挂载相应子树的证据。新测试要求同一用例的五项断言和整个测试的零失败 DONE，
五步是挂载、改变输入、移除、重挂、再次移除。仅有元数据、构造或布局尺寸检查不计。
探针检查 SwiftUI 返回树的挂载和销毁，不能证明每个像素、用户操作、异步分支或登录后页面可用。
Map.position 返回的原生地图会挂载。兼容层没有执行内容构建器，ForEach.map 是 MapContent 而非独立 View，单列构造与数据检查，不加到渲染数。
popover、fileExporter 检查修饰器所在的首帧。未操作选择器、写文件或向外发送。WindowGroup 只创建一次，重挂的是其根内容中的条件子树。
资源名称只用于触发无资源时的回退，不据此判定图标配色。原生对照与异常记录见 [状态](STATUS_cover.md)。
""")
Path('gpt/COVER.md').write_text('\n'.join(out), encoding='utf8')
with Path('gpt/cover_imports.tsv').open('w', encoding='utf8', newline='') as a:
    index = csv.writer(a, delimiter='\t',lineterminator='\n')
    index.writerow('target implementation symbol sdk image calls loads types modules baseline case binding'.split())
    for k in ordered+['NULL']:
        for s in (weak if k=='NULL' else groups[k]):
            for tag, image in data.items():
                if s not in image:
                    continue
                r = image[s]
                hits = r.get('call',[])
                owners = Counter()
                for _, names, _ in hits or [item for group in r.values() for item in group]:
                    owners.update(sorted(set(module(t) for t in names.split(','))))
                index.writerow([k,name_at(locations[k]) if k!='NULL' else '—',s,alias.get(s,('—',''))[0],tag,len(hits),
                                sum(len(r.get(t,[])) for t in ['ldr','add']),
                                sum(len(r.get(t,[])) for t in ['body','field','assoc','witness','keypath','descriptor']),
                                ','.join(n+'='+str(c) for n,c in owners.most_common()),before.get(k,''),after.get(k,''),
                                ('not indexed' if s not in alias else 'NULL') if k=='NULL' else 'export'])
print(len(groups), len(before), len(full), len(set(before)|full), 'remaining', sorted(set(groups)-set(before)-set(after)))
