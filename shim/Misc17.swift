// Assorted iOS 17/18 value types and modifiers (aliased to CC*). Behaviour is the closest iOS 16 equivalent,
// or a no-op where iOS 16 has nothing comparable (noted inline).
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - SensoryFeedback (UIKit feedback generators)

public struct CCSensoryFeedback: Equatable, Sendable {
    enum K: Equatable, Sendable {
        case success, warning, error, selection, increase, decrease, start, stop, alignment, levelChange, pathComplete
        case impact(Int, Double)   // 0..2 weight light/medium/heavy, 3..5 flexibility rigid/solid/soft
    }
    let k: K
    public static let success = CCSensoryFeedback(k: .success)
    public static let warning = CCSensoryFeedback(k: .warning)
    public static let error = CCSensoryFeedback(k: .error)
    public static let selection = CCSensoryFeedback(k: .selection)
    public static let increase = CCSensoryFeedback(k: .increase)
    public static let decrease = CCSensoryFeedback(k: .decrease)
    public static let start = CCSensoryFeedback(k: .start)
    public static let stop = CCSensoryFeedback(k: .stop)
    public static let alignment = CCSensoryFeedback(k: .alignment)
    public static let levelChange = CCSensoryFeedback(k: .levelChange)
    public static let pathComplete = CCSensoryFeedback(k: .pathComplete)
    public static let impact = CCSensoryFeedback(k: .impact(1, 1))
    public static func impact(weight: Weight = .medium, intensity: Double = 1.0) -> CCSensoryFeedback { .init(k: .impact(weight.v, intensity)) }
    public static func impact(flexibility: Flexibility, intensity: Double = 1.0) -> CCSensoryFeedback { .init(k: .impact(flexibility.v, intensity)) }

    public struct Weight: Equatable, Sendable {
        let v: Int
        public static let light = Weight(v: 0)
        public static let medium = Weight(v: 1)
        public static let heavy = Weight(v: 2)
    }
    public struct Flexibility: Equatable, Sendable {
        let v: Int
        public static let rigid = Flexibility(v: 3)
        public static let solid = Flexibility(v: 4)
        public static let soft = Flexibility(v: 5)
    }

    @MainActor func play() {
        switch k {
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning: UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .error: UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .selection, .increase, .decrease, .alignment, .levelChange, .pathComplete: UISelectionFeedbackGenerator().selectionChanged()
        case .start, .stop: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .impact(let s, let i):
            let styles: [UIImpactFeedbackGenerator.FeedbackStyle] = [.light, .medium, .heavy, .rigid, .medium, .soft]
            UIImpactFeedbackGenerator(style: styles[max(0, min(s, 5))]).impactOccurred(intensity: CGFloat(max(0, min(i, 1))))
        }
    }
}

struct CCSensoryModifier<T: Equatable>: ViewModifier {
    let trigger: T
    let pick: (T, T) -> CCSensoryFeedback?
    @State private var last: T?
    func body(content: Content) -> some View {
        content
            .onAppear { if last == nil { last = trigger } }
            .onChange(of: trigger) { new in
                let old = last ?? new
                last = new
                pick(old, new)?.play()
            }
    }
}

extension View {
    public func sensoryFeedback<T: Equatable>(_ feedback: CCSensoryFeedback, trigger: T) -> some View {
        modifier(CCSensoryModifier(trigger: trigger) { _, _ in feedback })
    }
    public func sensoryFeedback<T: Equatable>(_ feedback: CCSensoryFeedback, trigger: T,
                                              condition: @escaping (_ oldValue: T, _ newValue: T) -> Bool) -> some View {
        modifier(CCSensoryModifier(trigger: trigger) { o, n in condition(o, n) ? feedback : nil })
    }
    public func sensoryFeedback<T: Equatable>(trigger: T, _ feedback: @escaping (_ oldValue: T, _ newValue: T) -> CCSensoryFeedback?) -> some View {
        modifier(CCSensoryModifier(trigger: trigger, pick: feedback))
    }
}

// MARK: - KeyPress (iOS 16 SwiftUI has no key events: handlers never fire)

public struct CCKeyPress: @unchecked Sendable, CustomDebugStringConvertible {
    public let phase: Phases
    public let key: KeyEquivalent
    public let characters: String
    public let modifiers: EventModifiers

    public struct Phases: OptionSet, Sendable, CustomDebugStringConvertible {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let down = Phases(rawValue: 1)
        public static let `repeat` = Phases(rawValue: 2)
        public static let up = Phases(rawValue: 4)
        public static let all: Phases = [.down, .repeat, .up]
        public var debugDescription: String { "Phases(\(rawValue))" }
    }
    public enum Result: Sendable, Hashable {
        case handled
        case ignored
    }
    public var debugDescription: String { "KeyPress(\(characters))" }
}

extension View {
    public func onKeyPress(_ key: KeyEquivalent, action: @escaping () -> CCKeyPress.Result) -> some View { self }
    public func onKeyPress(_ key: KeyEquivalent, phases: CCKeyPress.Phases, action: @escaping (CCKeyPress) -> CCKeyPress.Result) -> some View { self }
    @available(iOS 17.0, *)   // Set<KeyEquivalent> needs Hashable; the body never touches it
    public func onKeyPress(keys: Set<KeyEquivalent>, phases: CCKeyPress.Phases = [.down, .repeat],
                           action: @escaping (CCKeyPress) -> CCKeyPress.Result) -> some View { self }
    public func onKeyPress(characters: CharacterSet, phases: CCKeyPress.Phases = [.down, .repeat],
                           action: @escaping (CCKeyPress) -> CCKeyPress.Result) -> some View { self }
    public func onKeyPress(phases: CCKeyPress.Phases = [.down, .repeat], action: @escaping (CCKeyPress) -> CCKeyPress.Result) -> some View { self }
}

// MARK: - TextSelection (selection binding is not driven on iOS 16)

public struct CCTextSelection: Equatable, Hashable {
    public enum Indices: Equatable, Hashable {
        case selection(Range<String.Index>)
        case multiSelection([Range<String.Index>])
    }
    public var indices: Indices
    public init(range: Range<String.Index>) { indices = .selection(range) }
    public init(insertionPoint: String.Index) { indices = .selection(insertionPoint..<insertionPoint) }
    public var isInsertion: Bool {
        if case .selection(let r) = indices { return r.isEmpty }
        return false
    }
}

extension TextField where Label == Text {
    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, selection: Binding<CCTextSelection?>,
                prompt: Text? = nil, axis: Axis? = nil) {
        self.init(titleKey, text: text, prompt: prompt, axis: axis ?? .horizontal)
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, text: Binding<String>, selection: Binding<CCTextSelection?>,
                                   prompt: Text? = nil, axis: Axis? = nil) {
        self.init(title, text: text, prompt: prompt, axis: axis ?? .horizontal)
    }
}

extension TextEditor {
    public init(text: Binding<String>, selection: Binding<CCTextSelection?>) { self.init(text: text) }
}

// MARK: - TextEditorStyle

public struct CCTextEditorStyleConfiguration {}

@preconcurrency @MainActor public protocol CCTextEditorStyle {
    associatedtype Body: View
    @ViewBuilder @MainActor @preconcurrency func makeBody(configuration: Self.Configuration) -> Self.Body
    typealias Configuration = CCTextEditorStyleConfiguration
}

public struct CCPlainTextEditorStyle: CCTextEditorStyle {
    public init() {}
    @MainActor @preconcurrency public func makeBody(configuration: Configuration) -> some View { EmptyView() }
}
public struct CCAutomaticTextEditorStyle: CCTextEditorStyle {
    public init() {}
    @MainActor @preconcurrency public func makeBody(configuration: Configuration) -> some View { EmptyView() }
}
public struct CCRoundedBorderTextEditorStyle: CCTextEditorStyle {
    public init() {}
    @MainActor @preconcurrency public func makeBody(configuration: Configuration) -> some View { EmptyView() }
}

struct CCTextEditorStyleModifier: ViewModifier {
    let plain: Bool
    func body(content: Content) -> some View {
        if plain { content.scrollContentBackground(.hidden) } else { content }
    }
}

extension View {
    public func textEditorStyle<S: CCTextEditorStyle>(_ style: S) -> some View {
        modifier(CCTextEditorStyleModifier(plain: style is CCPlainTextEditorStyle))
    }
}

// MARK: - PresentationSizing (iOS 16 sheets size themselves)

public struct CCPresentationSizingRoot {
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { proposal.replacingUnspecifiedDimensions() }
}
public struct CCPresentationSizingContext {}

public protocol CCPresentationSizing {
    func proposedSize(for root: CCPresentationSizingRoot, context: CCPresentationSizingContext) -> ProposedViewSize
}
public struct CCFittedPresentationSizing: CCPresentationSizing, Sendable {
    public func proposedSize(for root: CCPresentationSizingRoot, context: CCPresentationSizingContext) -> ProposedViewSize { .unspecified }
}
public struct CCFormPresentationSizing: CCPresentationSizing, Sendable {
    public func proposedSize(for root: CCPresentationSizingRoot, context: CCPresentationSizingContext) -> ProposedViewSize { .unspecified }
}
public struct CCPagePresentationSizing: CCPresentationSizing, Sendable {
    public func proposedSize(for root: CCPresentationSizingRoot, context: CCPresentationSizingContext) -> ProposedViewSize { .unspecified }
}
public struct CCAutomaticPresentationSizing: CCPresentationSizing, Sendable {
    public func proposedSize(for root: CCPresentationSizingRoot, context: CCPresentationSizingContext) -> ProposedViewSize { .unspecified }
}
extension CCPresentationSizing {
    public func sticky(horizontal: Bool = false, vertical: Bool = false) -> some CCPresentationSizing { self }
    // The one screen that asks for this (54c66b0, ApprovalSheet) sets its own sheet height through UIKit
    // (9583ba8, 9583bc8). A second owner of the height would fight with it.
    public func fitted(horizontal: Bool, vertical: Bool) -> some CCPresentationSizing { self }
}
extension CCPresentationSizing where Self == CCFormPresentationSizing { public static var form: CCFormPresentationSizing { .init() } }
extension CCPresentationSizing where Self == CCPagePresentationSizing { public static var page: CCPagePresentationSizing { .init() } }
extension CCPresentationSizing where Self == CCFittedPresentationSizing { public static var fitted: CCFittedPresentationSizing { .init() } }
extension CCPresentationSizing where Self == CCAutomaticPresentationSizing { public static var automatic: CCAutomaticPresentationSizing { .init() } }

// Reads the height the content asks for by itself. It does not depend on the height the sheet has now, so the sheet
// can grow, shrink, and come back after a rotation. nil for content that takes any height it gets (a photo grid, a list).
private struct CCNaturalHeight: Layout {
    let report: (CGFloat?) -> Void
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(proposal) ?? .zero
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let view = subviews.first else { return }
        let ideal = view.sizeThatFits(.init(width: bounds.width, height: nil)).height
        let most = view.sizeThatFits(.init(width: bounds.width, height: .infinity)).height
        report(ideal.isFinite && ideal > 0 && abs(most - ideal) < 1 ? ideal : nil)
        view.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
    }
}
private final class CCLastHeight { var value: CGFloat? }

private struct CCFittedSheet: ViewModifier {
    @State private var height: CGFloat?
    @State private var last = CCLastHeight()
    func body(content: Content) -> some View {
        let last = self.last, height = $height
        CCNaturalHeight { new in
            guard last.value != new else { return }
            last.value = new
            DispatchQueue.main.async { height.wrappedValue = last.value }
        }.callAsFunction { ZStack { content } }
        // Say nothing for flexible content: the sheet stays large, or at the heights the screen itself asks for.
        .background { if let h = self.height { Color.clear.presentationDetents([.height(h)]) } }
    }
}

extension View {
    @ViewBuilder public func presentationSizing<S: CCPresentationSizing>(_ sizing: S) -> some View {
        if sizing is CCFittedPresentationSizing { modifier(CCFittedSheet()) } else { self }
    }
}

// MARK: - ContentUnavailableView

public struct CCContentUnavailableView<Label: View, Description: View, Actions: View>: View {
    let label: Label
    let description: Description
    let actions: Actions
    public init(@ViewBuilder label: () -> Label, @ViewBuilder description: () -> Description, @ViewBuilder actions: () -> Actions) {
        self.label = label(); self.description = description(); self.actions = actions()
    }
    @MainActor @preconcurrency public var body: some View {
        VStack(spacing: 12) {
            label.font(.title2.weight(.semibold)).imageScale(.large).labelStyle(CCUnavailableLabelStyle())
            description.font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
            actions
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct CCUnavailableLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 10) {
            configuration.icon.font(.system(size: 44)).foregroundColor(.secondary)
            configuration.title
        }
    }
}

public struct CCSearchUnavailableContent {
    @MainActor @preconcurrency public struct Label: View {
        @MainActor @preconcurrency public var body: some View { SwiftUI.Label("No Results", systemImage: "magnifyingglass") }
    }
    @MainActor @preconcurrency public struct Description: View {
        let text: String
        @MainActor @preconcurrency public var body: some View {
            Text(text.isEmpty ? "Check the spelling or try a new search." : "No results for \u{201C}\(text)\u{201D}")
        }
    }
    @MainActor @preconcurrency public struct Actions: View {
        @MainActor @preconcurrency public var body: some View { EmptyView() }
    }
}

extension CCContentUnavailableView where Label == CCSearchUnavailableContent.Label, Description == CCSearchUnavailableContent.Description,
                                         Actions == CCSearchUnavailableContent.Actions {
    public static var search: CCContentUnavailableView<CCSearchUnavailableContent.Label, CCSearchUnavailableContent.Description, CCSearchUnavailableContent.Actions> {
        search(text: "")
    }
    public static func search(text: String) -> CCContentUnavailableView<Label, Description, Actions> {
        MainActor.assumeIsolated {
            CCContentUnavailableView(label: { CCSearchUnavailableContent.Label() },
                                     description: { CCSearchUnavailableContent.Description(text: text) },
                                     actions: { CCSearchUnavailableContent.Actions() })
        }
    }
}

// MARK: - Gestures

public struct CCMagnifyGesture: Gesture {
    public struct Value: Equatable, Sendable {
        public var time: Date
        public var magnification: CGFloat
        public var velocity: CGFloat
        public var startAnchor: UnitPoint
        public var startLocation: CGPoint
    }
    public var minimumScaleDelta: CGFloat
    public init(minimumScaleDelta: CGFloat = 0.01) { self.minimumScaleDelta = minimumScaleDelta }
    public var body: _MapGesture<MagnificationGesture, Value> {
        MagnificationGesture(minimumScaleDelta: minimumScaleDelta).map {
            Value(time: Date(), magnification: $0, velocity: 0, startAnchor: .center, startLocation: .zero)
        }
    }
}

public struct CCRotateGesture: Gesture {
    public struct Value: Equatable, Sendable {
        public var time: Date
        public var rotation: Angle
        public var velocity: Angle
        public var startAnchor: UnitPoint
        public var startLocation: CGPoint
    }
    public var minimumAngleDelta: Angle
    public init(minimumAngleDelta: Angle = .degrees(1)) { self.minimumAngleDelta = minimumAngleDelta }
    public var body: _MapGesture<RotationGesture, Value> {
        RotationGesture(minimumAngleDelta: minimumAngleDelta).map {
            Value(time: Date(), rotation: $0, velocity: .zero, startAnchor: .center, startLocation: .zero)
        }
    }
}

// MARK: - safeAreaPadding (iOS 17)

public struct CCSafeAreaPaddingModifier: ViewModifier {
    var edges: Edge.Set
    var insets: EdgeInsets?
    public init(edges: Edge.Set, insets: EdgeInsets?) { self.edges = edges; self.insets = insets }
    public func body(content: Content) -> some View {
        let i = insets ?? EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        content
            .safeAreaInset(edge: .top, spacing: 0) { ccSpacer16(height: edges.contains(.top) ? i.top : 0) }
            .safeAreaInset(edge: .bottom, spacing: 0) { ccSpacer16(height: edges.contains(.bottom) ? i.bottom : 0) }
            .safeAreaInset(edge: .leading, spacing: 0) { ccSpacer16(width: edges.contains(.leading) ? i.leading : 0) }
            .safeAreaInset(edge: .trailing, spacing: 0) { ccSpacer16(width: edges.contains(.trailing) ? i.trailing : 0) }
    }
}

// MARK: - Toolbar / navigation values

public struct CCToolbarDefaultItemKind {
    let k: Int
    public static let sidebarToggle = CCToolbarDefaultItemKind(k: 0)
    public static let title = CCToolbarDefaultItemKind(k: 1)
}

public struct CCToolbarTitleDisplayMode {
    let mode: NavigationBarItem.TitleDisplayMode
    public static var automatic: CCToolbarTitleDisplayMode { .init(mode: .automatic) }
    public static var large: CCToolbarTitleDisplayMode { .init(mode: .large) }
    public static var inlineLarge: CCToolbarTitleDisplayMode { .init(mode: .inline) }
    public static var inline: CCToolbarTitleDisplayMode { .init(mode: .inline) }
}

extension View {
    public func toolbar(removing defaultItemKind: CCToolbarDefaultItemKind?) -> some View { self }
    public func toolbarTitleDisplayMode(_ mode: CCToolbarTitleDisplayMode) -> some View { navigationBarTitleDisplayMode(mode.mode) }
}

public struct CCContainerBackgroundPlacement: Sendable, Hashable {
    let k: Int
    public static let tabView = CCContainerBackgroundPlacement(k: 0)
    public static let navigation = CCContainerBackgroundPlacement(k: 1)
    public static let navigationSplitView = CCContainerBackgroundPlacement(k: 2)
    public static let window = CCContainerBackgroundPlacement(k: 3)
}

extension View {
    public func containerBackground<S: ShapeStyle>(_ style: S, for container: CCContainerBackgroundPlacement) -> some View {
        background(style, ignoresSafeAreaEdges: .all)
    }
}

// MARK: - Typesetting language (no iOS 16 equivalent)

public struct CCTypesettingLanguage: Sendable, Equatable {
    let id: String?
    public static let automatic = CCTypesettingLanguage(id: nil)
    public static func explicit(_ language: Locale.Language) -> CCTypesettingLanguage { .init(id: language.maximalIdentifier) }
}

extension View {
    public func typesettingLanguage(_ language: Locale.Language, isEnabled: Bool = true) -> some View { self }
    public func typesettingLanguage(_ language: CCTypesettingLanguage, isEnabled: Bool = true) -> some View { self }
}
extension Text {
    public func typesettingLanguage(_ language: Locale.Language, isEnabled: Bool = true) -> Text { self }
    public func typesettingLanguage(_ language: CCTypesettingLanguage, isEnabled: Bool = true) -> Text { self }
}

// MARK: - Environment values

public struct CCBackgroundProminence: Hashable, Sendable {
    let k: Int
    public static let standard = CCBackgroundProminence(k: 0)
    public static let increased = CCBackgroundProminence(k: 1)
}

public struct CCImageDynamicRange: Hashable, Sendable {
    let k: Int
    public static let standard = CCImageDynamicRange(k: 0)
    public static let constrainedHigh = CCImageDynamicRange(k: 1)
    public static let high = CCImageDynamicRange(k: 2)
}

public struct CCListSectionSpacing: Sendable {
    let v: CGFloat?
    public static let `default` = CCListSectionSpacing(v: nil)
    public static let compact = CCListSectionSpacing(v: 8)
    public static func custom(_ spacing: CGFloat) -> CCListSectionSpacing { .init(v: spacing) }
}

public struct CCListSectionSpacingTraitKey: _ViewTraitKey {
    public static var defaultValue: CCListSectionSpacing? { nil }
}

struct CCBackgroundProminenceKey: EnvironmentKey { static let defaultValue = CCBackgroundProminence.standard }
struct CCDynamicRangeKey: EnvironmentKey { static let defaultValue: CCImageDynamicRange? = nil }
struct CCListSectionSpacingKey: EnvironmentKey { static let defaultValue: CCListSectionSpacing? = nil }
struct CCNavIndicatorKey: EnvironmentKey { static let defaultValue: Visibility = .automatic }
struct CCOverlayZKey: EnvironmentKey { static let defaultValue: Int = 0 }
struct CCSplitAxisKey: EnvironmentKey { static let defaultValue: Axis? = nil }

extension EnvironmentValues {
    public var backgroundProminence: CCBackgroundProminence {
        get { self[CCBackgroundProminenceKey.self] } set { self[CCBackgroundProminenceKey.self] = newValue }
    }
    public var allowedDynamicRange: CCImageDynamicRange? {
        get { self[CCDynamicRangeKey.self] } set { self[CCDynamicRangeKey.self] = newValue }
    }
    public var listSectionSpacing: CCListSectionSpacing? {
        get { self[CCListSectionSpacingKey.self] } set { self[CCListSectionSpacingKey.self] = newValue }
    }
    public var navigationIndicatorVisibility: Visibility {
        get { self[CCNavIndicatorKey.self] } set { self[CCNavIndicatorKey.self] = newValue }
    }
    public var overlayArrangementZIndex: Int {
        get { self[CCOverlayZKey.self] } set { self[CCOverlayZKey.self] = newValue }
    }
    public var splitArrangementAxis: Axis? {
        get { self[CCSplitAxisKey.self] } set { self[CCSplitAxisKey.self] = newValue }
    }
}

extension View {
    public func allowedDynamicRange(_ range: CCImageDynamicRange?) -> some View { self }

    /// The SDK declares this `@inlinable`, so the application spells the result as exactly this pair of
    /// modifiers and copies and destroys the returned value with that layout. iOS 16 SwiftUI exports a function
    /// of the same name that returns something else: the key path word then stays unset and is released when
    /// the view value dies. The application's call is bound here instead (`apps/<app>/data/genuine_CGF.tsv`).
    public func listSectionSpacing(_ spacing: CCListSectionSpacing) -> some View {
        let key: WritableKeyPath<EnvironmentValues, CCListSectionSpacing?> = \.listSectionSpacing
        let result: ModifiedContent<ModifiedContent<Self, _TraitWritingModifier<CCListSectionSpacingTraitKey>>,
                                    _EnvironmentKeyWritingModifier<CCListSectionSpacing?>> =
            modifier(_TraitWritingModifier<CCListSectionSpacingTraitKey>(value: spacing))
                .modifier(_EnvironmentKeyWritingModifier(keyPath: key, value: spacing))
        return result
    }
}
extension Image {
    public func allowedDynamicRange(_ range: CCImageDynamicRange?) -> Image { self }
}

// MARK: - fileExporter with several content types (iOS 17)

extension View {
    public func fileExporter<D: FileDocument>(isPresented: Binding<Bool>, document: D?, contentTypes: [UTType] = [],
                                              defaultFilename: String? = nil,
                                              onCompletion: @escaping (Result<URL, any Error>) -> Void,
                                              onCancellation: @escaping () -> Void = {}) -> some View {
        fileExporter(isPresented: isPresented, document: document, contentType: contentTypes.first ?? D.writableContentTypes.first ?? .data,
                     defaultFilename: defaultFilename, onCompletion: onCompletion)
    }
}

// MARK: - toolbar `if #available` content (iOS 17.5) and `.transaction(value:)` (iOS 17)

/// Retain the original item in the single reference field used by the frozen
/// wrapper. Extract a typed view on the main actor only if this branch renders.
@frozen public struct CCLimitedAvailabilityToolbarContent: ToolbarContent, CustomizableToolbarContent {
    @usableFromInline let storage: AnyObject
    public init<C: ToolbarContent>(erasing content: C) { storage = CCToolbarBox(content) }
    @MainActor @preconcurrency public var body: some CustomizableToolbarContent {
        let item = (storage as? CCToolbarBox)?.render() ?? CCToolbarDisplay()
        ToolbarItem(id: item.id, placement: item.placement) { item.content }
    }
}

private struct CCToolbarDisplay {
    var id = "gptc.limitedAvailability"
    var placement: ToolbarItemPlacement = .automatic
    var content = AnyView(EmptyView())
}
private protocol CCToolbarSource {
    @MainActor func display() -> CCToolbarDisplay
}
// ToolbarItem does not publicly expose its view on 16. Limit reflection to
// concrete system items, never evaluate an arbitrary ToolbarContent.body
// (primitive types can have Body == Never), and never reinterpret memory.
@MainActor private func ccToolbarItem<V: View>(_ item: Any, _ type: V.Type) -> CCToolbarDisplay {
    var result = CCToolbarDisplay()
    for field in Mirror(reflecting: item).children {
        if let view = field.value as? V { result.content = AnyView(view) }
        if let p = field.value as? ToolbarItemPlacement { result.placement = p }
        if field.label == "id", let id = field.value as? String { result.id = id }
    }
    return result
}
extension ToolbarItem: CCToolbarSource {
    @MainActor fileprivate func display() -> CCToolbarDisplay { ccToolbarItem(self, Content.self) }
}
extension ToolbarItemGroup: CCToolbarSource {
    @MainActor fileprivate func display() -> CCToolbarDisplay { ccToolbarItem(self, Content.self) }
}
private final class CCToolbarBox {
    let render: @MainActor () -> CCToolbarDisplay
    init<C: ToolbarContent>(_ original: C) {
        render = { (original as? CCToolbarSource)?.display() ?? CCToolbarDisplay() }
    }
}

// Keep the last delivered value per mounted view, outside the frozen wrapper.
// An unrelated child may start a transaction without reevaluating this body.
private final class CCTransactionSample<V: Equatable> {
    private let lock = NSLock()
    private var previous: V?
    func changed(_ value: V) -> Bool {
        lock.lock()
        let old = previous
        previous = .some(value)
        lock.unlock()
        return old.map { $0 != value } ?? false
    }
}
private struct CCTransactionObserver<V: Equatable>: ViewModifier {
    let value: V
    let transform: (inout Transaction) -> Void
    @State private var sample = CCTransactionSample<V>()
    func body(content: Content) -> some View {
        let history = sample
        return content.transaction { tx in
            if history.changed(value) { transform(&tx) }
        }.onAppear { _ = history.changed(value) }
    }
}

@frozen public struct CC_ValueTransactionModifier<Value: Equatable>: ViewModifier {
    public var value: Value
    public var transform: (inout Transaction) -> Void
    @inlinable public init(value: Value, transform: @escaping (inout Transaction) -> Void) {
        self.value = value
        self.transform = transform
    }
    public func body(content: Content) -> some View {
        content.modifier(CCTransactionObserver(value: value, transform: transform))
    }
}
