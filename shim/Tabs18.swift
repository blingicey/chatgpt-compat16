// iOS 18 Tab API, shaders, TextRenderer, matched/navigation transitions and small iOS 17 shape styles
// (aliased to CC*). Tab content is turned into iOS 16 TabView children (content.tabItem{label}.tag(value)).
import SwiftUI
import UIKit

// MARK: - TabContent

// SDK: `associatedtype TabValue: Hashable where Self.TabValue == Self.Body.TabValue`. The same-type clause
// takes no witness-table slot; it is left out so ForEach/Never can conform here.
@preconcurrency @MainActor public protocol CCTabContent<TabValue> {
    associatedtype TabValue: Hashable
    associatedtype _IdentifiedView: View = CC_TabContentBodyAdaptor<Self>
    @MainActor @preconcurrency var _identifiedView: Self._IdentifiedView { get }
    associatedtype Body: CCTabContent
    @CCTabContentBuilder<Self.TabValue> @MainActor @preconcurrency var body: Self.Body { get }
}

public struct CC_TabContentBodyAdaptor<C: CCTabContent>: View {
    let content: C
    @MainActor @preconcurrency public var body: C.Body._IdentifiedView { content.body._identifiedView }
}

extension CCTabContent where Self._IdentifiedView == CC_TabContentBodyAdaptor<Self> {
    @MainActor @preconcurrency public var _identifiedView: CC_TabContentBodyAdaptor<Self> { CC_TabContentBodyAdaptor(content: self) }
}

extension Never: CCTabContent {
    public typealias TabValue = Never
    @MainActor @preconcurrency public var _identifiedView: Never { ccFatalAPI("Never._identifiedView.getter") }
}

@resultBuilder public struct CCTabContentBuilder<TabValue: Hashable> {
    public struct Content<C: CCTabContent>: View {
        let content: C
        @MainActor @preconcurrency public var body: some View { content._identifiedView }
    }
    public static func buildExpression(_ content: some CCTabContent<TabValue>) -> some CCTabContent<TabValue> { content }
    public static func buildBlock(_ content: some CCTabContent<TabValue>) -> some CCTabContent<TabValue> { content }
    public static func buildBlock<C0: CCTabContent, C1: CCTabContent>(_ c0: C0, _ c1: C1) -> some CCTabContent<TabValue>
        where TabValue == C0.TabValue, C0.TabValue == C1.TabValue {
        MainActor.assumeIsolated { CC_TupleTabContent<TabValue, (C0._IdentifiedView, C1._IdentifiedView)>((c0._identifiedView, c1._identifiedView)) }
    }
    @MainActor public static func buildBlock<C0: CCTabContent, C1: CCTabContent, C2: CCTabContent>(
        _ c0: C0, _ c1: C1, _ c2: C2) -> some CCTabContent<TabValue>
        where TabValue == C0.TabValue, C0.TabValue == C1.TabValue, C1.TabValue == C2.TabValue {
        CC_TupleTabContent<TabValue, (C0._IdentifiedView, C1._IdentifiedView, C2._IdentifiedView)>(
            (c0._identifiedView, c1._identifiedView, c2._identifiedView))
    }
}

@frozen @MainActor @preconcurrency public struct CC_TupleTabContent<T: Hashable, U>: CCTabContent {
    public typealias TabValue = T
    @MainActor @preconcurrency public let _identifiedView: TupleView<U>
    @inlinable @MainActor @preconcurrency public init(_ content: U) { _identifiedView = .init(content) }
    @MainActor @preconcurrency public var body: CC_TupleTabContent<T, U> { return self }
}

private enum CCTabIdentity<Key: Hashable>: Hashable {
    case value(Key)
    case position(Int)
}

extension ForEach: CCTabContent where Content: CCTabContent {
    public typealias TabValue = Content.TabValue
    @MainActor @preconcurrency public var body: Never { return ccFatalAPI("ForEach<CCTabContent>.body.getter") }
    @MainActor @preconcurrency public var _identifiedView: some View {
        // A tab's selection tag doesn't preserve its local state on reorder.
        // Read only the original ForEach's typed key path, never infer it.
        typealias Path = KeyPath<Data.Element, ID>
        var identity: Path?
        for field in Mirror(reflecting: self).children {
            if let path = field.value as? Path { identity = path; break }
            let value = Mirror(reflecting: field.value)
            guard value.displayStyle == .enum else { continue }
            if let path = value.children.first(where: {
                $0.label == "keyPath" && $0.value is Path
            })?.value as? Path { identity = path; break }
        }
        // Keep a single ForEach at the root so TabView sees each page.
        var items = data.enumerated().map { i, item -> (id: CCTabIdentity<ID>, item: Data.Element) in
            if let identity { return (.value(item[keyPath: identity]), item) }
            return (.position(i), item)
        }
        // Ids that repeat cannot tell pages apart: use positions, as before.
        if identity != nil, Set(items.map { $0.id }).count != items.count {
            items = data.enumerated().map { (id: CCTabIdentity<ID>.position($0.offset), item: $0.element) }
        }
        return SwiftUI.ForEach(items, id: \.id) { row in content(row.item)._identifiedView }
    }
}

public struct CCDefaultTabLabel: View {
    let title: Text
    let image: Image?
    @MainActor @preconcurrency public var body: some View {
        SwiftUI.Label(title: { title }, icon: { image ?? Image(systemName: "circle") })
    }
}

public struct CCTabRole: Hashable, Sendable {
    let k: Int
    public static var search: CCTabRole { CCTabRole(k: 0) }
}

public struct CCTab<Value, Content, Label> {
    let value: Value
    let content: Content
    let label: Label
}

extension CCTab: CCTabContent where Value: Hashable, Content: View, Label: View {
    public typealias TabValue = Value
    @MainActor @preconcurrency public var _identifiedView: some View {
        content.modifier(CCTabPageInset(unlabelled: Label.self == EmptyView.self))
            .tabItem { label }.tag(value)
    }
    @MainActor @preconcurrency public var body: CCTab<Value, Content, Label> { return self }

    // Carry the badge on the iOS 16 child view. No extra stored property on
    // Tab, and no dependency on a newer SwiftUI tab representation.
    @MainActor public func badge(_ count: Int) -> CCTab<Value, some View, Label> {
        CCTab<Value, _, Label>(value: value, content: content.badge(count), label: label)
    }

    public init(value: Value, @ViewBuilder content: () -> Content) where Label == EmptyView {
        self.init(value: value, content: content(), label: EmptyView())
    }
    public init(value: Value, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.init(value: value, content: content(), label: label())
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, systemImage: String, value: Value, @ViewBuilder content: () -> Content) where Label == CCDefaultTabLabel {
        self.init(value: value, content: content(), label: CCDefaultTabLabel(title: Text(title), image: Image(systemName: systemImage)))
    }
    public init(_ titleKey: LocalizedStringKey, systemImage: String, value: Value, @ViewBuilder content: () -> Content) where Label == CCDefaultTabLabel {
        self.init(value: value, content: content(), label: CCDefaultTabLabel(title: Text(titleKey), image: Image(systemName: systemImage)))
    }
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, image: String, value: Value, @ViewBuilder content: () -> Content) where Label == CCDefaultTabLabel {
        self.init(value: value, content: content(), label: CCDefaultTabLabel(title: Text(title), image: Image(image)))
    }
    public init(_ titleKey: LocalizedStringKey, image: String, value: Value, @ViewBuilder content: () -> Content) where Label == CCDefaultTabLabel {
        self.init(value: value, content: content(), label: CCDefaultTabLabel(title: Text(titleKey), image: Image(image)))
    }
    public init(value: Value, role: CCTabRole?, @ViewBuilder content: () -> Content) where Label == CCDefaultTabLabel {
        self.init(value: value, content: content(), label: CCDefaultTabLabel(title: Text("Search"), image: Image(systemName: "magnifyingglass")))
    }
}

extension TabView {
    public init<C: CCTabContent>(selection: Binding<SelectionValue>, @CCTabContentBuilder<SelectionValue> content: () -> C)
        where Content == CCTabContentBuilder<SelectionValue>.Content<C> {
        self.init(selection: selection) { CCTabContentBuilder<SelectionValue>.Content(content: content()) }
    }
}

// iOS 18 .tabBarOnly shows what DefaultTabViewStyle shows on iOS 16. The graph checks the type of every
// value it reads ("invalid value type for attribute", then abort), so a _GraphValue must never be reinterpreted.
// Derive a value of the system type through the public key path subscript instead: the graph then owns an
// attribute of exactly that type. Both styles are empty, so the two values have the same layout.
extension _TabViewValue where Style == CCTabBarOnlyTabViewStyle {
    fileprivate var ccSystemStyle: _TabViewValue<DefaultTabViewStyle, SelectionValue> {
        unsafeBitCast(self, to: _TabViewValue<DefaultTabViewStyle, SelectionValue>.self)
    }
}

public struct CCTabBarOnlyTabViewStyle: TabViewStyle {
    public init() {}
    nonisolated public static func _makeView<SelectionValue: Hashable>(value: _GraphValue<_TabViewValue<CCTabBarOnlyTabViewStyle, SelectionValue>>,
                                                                      inputs: _ViewInputs) -> _ViewOutputs {
        DefaultTabViewStyle._makeView(value: value[\.ccSystemStyle], inputs: inputs)
    }
    nonisolated public static func _makeViewList<SelectionValue: Hashable>(value: _GraphValue<_TabViewValue<CCTabBarOnlyTabViewStyle, SelectionValue>>,
                                                                          inputs: _ViewListInputs) -> _ViewListOutputs {
        DefaultTabViewStyle._makeViewList(value: value[\.ccSystemStyle], inputs: inputs)
    }
}

// MARK: - Shaders (no Metal shader effects on iOS 16: effects are skipped)

public struct CCShader: Equatable, Sendable {
    public struct Argument: Equatable, Sendable {
        enum V: Equatable, Sendable { case floats([Float]), color(Color), data(Data), bounds, other }
        let v: V
        public static func _float(_ x: Float) -> Argument { .init(v: .floats([x])) }
        public static func _float2(_ x: Float, _ y: Float) -> Argument { .init(v: .floats([x, y])) }
        public static func _float3(_ x: Float, _ y: Float, _ z: Float) -> Argument { .init(v: .floats([x, y, z])) }
        public static func _float4(_ x: Float, _ y: Float, _ z: Float, _ w: Float) -> Argument { .init(v: .floats([x, y, z, w])) }
        public static func floatArray(_ array: [Float]) -> Argument { .init(v: .floats(array)) }
        public static var boundingRect: Argument { .init(v: .bounds) }
        public static func color(_ color: Color) -> Argument { .init(v: .color(color)) }
        public static func colorArray(_ array: [Color]) -> Argument { .init(v: .other) }
        public static func image(_ image: Image) -> Argument { .init(v: .other) }
        public static func data(_ data: Data) -> Argument { .init(v: .data(data)) }
    }
    public var function: CCShaderFunction
    public var arguments: [Argument]
    public var dithersColor: Bool = false
    public init(function: CCShaderFunction, arguments: [Argument]) { self.function = function; self.arguments = arguments }
}

@dynamicMemberLookup public struct CCShaderLibrary: Equatable, @unchecked Sendable {
    let id: String
    public static let `default` = CCShaderLibrary(id: "default")
    public static func bundle(_ bundle: Bundle) -> CCShaderLibrary { .init(id: bundle.bundlePath) }
    public init(data: Data) { id = "data:\(data.count)" }
    public init(url: URL) { id = url.absoluteString }
    init(id: String) { self.id = id }
    public static subscript(dynamicMember name: String) -> CCShaderFunction { CCShaderFunction(library: .default, name: name) }
    public subscript(dynamicMember name: String) -> CCShaderFunction { CCShaderFunction(library: self, name: name) }
}

@dynamicCallable public struct CCShaderFunction: Equatable, Sendable {
    public var library: CCShaderLibrary
    public var name: String
    public init(library: CCShaderLibrary, name: String) { self.library = library; self.name = name }
    public func dynamicallyCall(withArguments args: [CCShader.Argument]) -> CCShader { CCShader(function: self, arguments: args) }
}

extension View {
    // No shaders on iOS 16. "dotBall" (the streaming indicator) draws a ball on a bare Rectangle: clip it to a
    // circle so it is not a solid square; every other shader leaves the base view as is.
    @ViewBuilder public func colorEffect(_ shader: CCShader, isEnabled: Bool = true) -> some View {
        if isEnabled, shader.function.name == "dotBall" {
            self.mask { Circle() }
        } else {
            self
        }
    }
    public func distortionEffect(_ shader: CCShader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some View { self }
    public func layerEffect(_ shader: CCShader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some View { self }
}

extension CCVisualEffect {
    public func colorEffect(_ shader: CCShader, isEnabled: Bool = true) -> some CCVisualEffect { self }
    public func distortionEffect(_ shader: CCShader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some CCVisualEffect { self }
    public func layerEffect(_ shader: CCShader, maxSampleOffset: CGSize, isEnabled: Bool = true) -> some CCVisualEffect { self }
}

// MARK: - TextRenderer (iOS 16 draws text itself; a custom renderer is not consulted)

public struct CCTextProxy {
    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { proposal.replacingUnspecifiedDimensions() }
}

public struct CCTextLayout: RandomAccessCollection, Equatable {
    public struct TypographicBounds: Equatable {
        public var origin: CGPoint = .zero
        public var width: CGFloat = 0
        public var ascent: CGFloat = 0
        public var descent: CGFloat = 0
        public var leading: CGFloat = 0
        public var rect: CGRect { CGRect(x: origin.x, y: origin.y - ascent, width: width, height: ascent + descent) }
    }
    @frozen public struct DrawingOptions: OptionSet {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public init() { rawValue = 0 }
        public static var disablesSubpixelQuantization: DrawingOptions { .init(rawValue: 1) }
    }
    public struct Run: RandomAccessCollection, Equatable {
        public var startIndex: Int { 0 }
        public var endIndex: Int { 0 }
        public typealias Element = RunSlice
        public typealias SubSequence = RunSlice
        public subscript(index: Int) -> RunSlice { self[index ..< index + 1] }
        public subscript(bounds: Range<Int>) -> RunSlice { RunSlice(run: self, indices: bounds) }
        // Keep the pre-342 direct entry point for callers of the old stand-in.
        @_disfavoredOverload public subscript(index: Int) -> Int { index }
        public var typographicBounds: TypographicBounds { TypographicBounds() }
    }
    public struct Line: RandomAccessCollection, Equatable {
        let runs: [Run]
        public var startIndex: Int { 0 }
        public var endIndex: Int { runs.count }
        public subscript(index: Int) -> Run { runs[index] }
        public var typographicBounds: TypographicBounds { TypographicBounds() }
    }
    let lines: [Line]
    public var isTruncated: Bool { false }
    public var startIndex: Int { 0 }
    public var endIndex: Int { lines.count }
    public subscript(index: Int) -> Line { lines[index] }
}

public protocol CCTextRenderer: Animatable {
    func draw(layout: CCTextLayout, in ctx: inout GraphicsContext)
    func sizeThatFits(proposal: ProposedViewSize, text: CCTextProxy) -> CGSize
    var displayPadding: EdgeInsets { get }
}
extension CCTextRenderer {
    public func sizeThatFits(proposal: ProposedViewSize, text: CCTextProxy) -> CGSize { text.sizeThatFits(proposal) }
    public var displayPadding: EdgeInsets { EdgeInsets() }
}

@frozen public struct CC_TextRendererViewModifier<Renderer: CCTextRenderer>: ViewModifier {
    public var renderer: Renderer
    @inlinable public init(renderer: Renderer) { self.renderer = renderer }
    public func body(content: Content) -> some View { content }
}

extension View {
    public func textRenderer<T: CCTextRenderer>(_ renderer: T) -> some View { modifier(CC_TextRendererViewModifier(renderer: renderer)) }
}

extension GraphicsContext {
    public func draw(_ line: CCTextLayout.Line, options: CCTextLayout.DrawingOptions = .init()) {}
    public func draw(_ run: CCTextLayout.Run, options: CCTextLayout.DrawingOptions = .init()) {}
}

// MARK: - matchedTransitionSource / navigationTransition (iOS 18 zoom transitions: plain push on iOS 16)

public struct CC_ResolvedMatchedTransitionSourceConfiguration: Sendable {}

public protocol CCMatchedTransitionSourceConfiguration: Sendable {
    func _update(configuration: inout CC_ResolvedMatchedTransitionSourceConfiguration)
}
extension CCMatchedTransitionSourceConfiguration {
    public func shadow(color: Color = Color(.sRGBLinear, white: 0, opacity: 0.33), radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some CCMatchedTransitionSourceConfiguration { self }
    public func clipShape(_ shape: RoundedRectangle) -> some CCMatchedTransitionSourceConfiguration { self }
    public func clipShape<S: Shape>(_ shape: S) -> some CCMatchedTransitionSourceConfiguration { self }
    public func background(_ style: Color) -> some CCMatchedTransitionSourceConfiguration { self }
    public func background<S: ShapeStyle>(_ style: S) -> some CCMatchedTransitionSourceConfiguration { self }
}
public struct CCEmptyMatchedTransitionSourceConfiguration: CCMatchedTransitionSourceConfiguration {
    public func _update(configuration: inout CC_ResolvedMatchedTransitionSourceConfiguration) {}
}

public struct CC_NavigationTransitionInputs: Sendable {}
public struct CC_NavigationTransitionOutputs: Sendable {}
public protocol CCNavigationTransition {
    func _outputs(for inputs: CC_NavigationTransitionInputs) -> CC_NavigationTransitionOutputs
}
public struct CCAutomaticNavigationTransition: CCNavigationTransition, Sendable {
    public func _outputs(for inputs: CC_NavigationTransitionInputs) -> CC_NavigationTransitionOutputs { .init() }
}
public struct CCZoomNavigationTransition: CCNavigationTransition, Sendable {
    public func _outputs(for inputs: CC_NavigationTransitionInputs) -> CC_NavigationTransitionOutputs { .init() }
}
extension CCNavigationTransition where Self == CCAutomaticNavigationTransition {
    public static var automatic: CCAutomaticNavigationTransition { .init() }
}
extension CCNavigationTransition where Self == CCZoomNavigationTransition {
    public static func zoom(sourceID: some Hashable, in namespace: Namespace.ID) -> CCZoomNavigationTransition { .init() }
}

extension View {
    public func navigationTransition(_ style: some CCNavigationTransition) -> some View { self }
    public func matchedTransitionSource(id: some Hashable, in namespace: Namespace.ID) -> some View { self }
    public func matchedTransitionSource(id: some Hashable, in namespace: Namespace.ID,
                                        configuration: (CCEmptyMatchedTransitionSourceConfiguration) -> some CCMatchedTransitionSourceConfiguration) -> some View { self }
}

// MARK: - iOS 17 shape styles and shapes (forward to an iOS 16 style)

@frozen public struct CCLinkShapeStyle: ShapeStyle {
    public init() {}
    public func _apply(to shape: inout _ShapeStyle_Shape) { Color.accentColor._apply(to: &shape) }
}
@frozen public struct CCPlaceholderTextShapeStyle: ShapeStyle {
    public init() {}
    public func _apply(to shape: inout _ShapeStyle_Shape) { Color(uiColor: .placeholderText)._apply(to: &shape) }
}
@frozen public struct CCFillShapeStyle: ShapeStyle {
    public init() {}
    public func _apply(to shape: inout _ShapeStyle_Shape) { Color(uiColor: .systemFill)._apply(to: &shape) }
}
@frozen public struct CCHierarchicalShapeStyleModifier<Base: ShapeStyle>: ShapeStyle {
    @usableFromInline var base: Base
    @usableFromInline var level: Int
    public func _apply(to shape: inout _ShapeStyle_Shape) { base._apply(to: &shape) }
}

@frozen public struct CC_ShapeSubtraction<T: Shape, U: Shape>: Shape {
    @usableFromInline var lhs: T
    @usableFromInline var rhs: U
    @usableFromInline var eoFill: Bool
    nonisolated public func path(in r: CGRect) -> Path {
        Path(lhs.path(in: r).cgPath.subtracting(rhs.path(in: r).cgPath, using: eoFill ? .evenOdd : .winding))
    }
    nonisolated public func sizeThatFits(_ p: ProposedViewSize) -> CGSize { lhs.sizeThatFits(p) }
    @available(iOS 17.0, *) nonisolated public var layoutDirectionBehavior: SwiftUI.LayoutDirectionBehavior { .fixed }
    public var animatableData: AnimatablePair<T.AnimatableData, U.AnimatableData> {
        get { AnimatablePair(lhs.animatableData, rhs.animatableData) }
        set { lhs.animatableData = newValue.first; rhs.animatableData = newValue.second }
    }
}

struct CCSizedShape<S: Shape>: Shape {
    var shape: S
    var size: CGSize
    var anchor: UnitPoint
    @available(iOS 17.0, *) nonisolated var layoutDirectionBehavior: SwiftUI.LayoutDirectionBehavior { .fixed }
    func path(in r: CGRect) -> Path {
        let o = CGPoint(x: r.minX + (r.width - size.width) * anchor.x, y: r.minY + (r.height - size.height) * anchor.y)
        return shape.path(in: CGRect(origin: o, size: size))
    }
}
extension Shape {
    nonisolated public func size(_ size: CGSize, anchor: UnitPoint) -> some Shape { CCSizedShape(shape: self, size: size, anchor: anchor) }
}
