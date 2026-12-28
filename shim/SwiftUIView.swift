// iOS 17/18 View modifiers whose arguments are all iOS 16 types: real or closest iOS 16 behaviour,
// identity where the feature has no visible effect at launch. Paired to the originals by tools/aliases.py.
import SwiftUI
import UIKit

// MARK: - accessibility(..., isEnabled:)  (iOS 17)

extension View {
    public func accessibilityHidden(_ hidden: Bool, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityHidden(hidden) : accessibilityAddTraits([])
    }
    public func accessibilityIdentifier(_ identifier: String, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityIdentifier(identifier) : accessibilityAddTraits([])
    }
    public func accessibilityLabel(_ label: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityLabel(label) : accessibilityAddTraits([])
    }
    @_disfavoredOverload
    public func accessibilityLabel<S: StringProtocol>(_ label: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityLabel(Text(label)) : accessibilityAddTraits([])
    }
    public func accessibilityValue(_ valueDescription: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityValue(valueDescription) : accessibilityAddTraits([])
    }
    @_disfavoredOverload
    public func accessibilityValue<S: StringProtocol>(_ value: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityValue(Text(value)) : accessibilityAddTraits([])
    }
    @_disfavoredOverload
    public func accessibilityHint<S: StringProtocol>(_ hint: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityHint(Text(hint)) : accessibilityAddTraits([])
    }
}

// MARK: - onChange(of:initial:)  (iOS 17)

@_silgen_name("gptc_focus_change_scope")
private func ccFocusChangeScope(_ phase: Int32) -> Int32

// The iOS 16 action captures the *previous* view. Carry the iOS 17 action in
// the new value supplied by SwiftUI, comparing just the observed property.
// This pairs the action with its own update even across coalesced writes.
private struct CCChangeValue<V: Equatable>: Equatable {
    let value: V
    let action: (V, V) -> Void
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.value == rhs.value }
    func run(from old: V, initial: Bool) {
        // Mark the synchronous call only. Never retain or log its arguments.
        let saved = ccFocusChangeScope(initial ? 1 : 2)
        defer { _ = ccFocusChangeScope(saved) }
        action(old, value)
    }
}

struct CCOnChange<V: Equatable>: ViewModifier {
    let value: V
    let initial: Bool
    let action: (V, V) -> Void
    @State private var started = false
    func body(content: Content) -> some View {
        let change = CCChangeValue(value: value, action: action)
        return content
            .onAppear {
                guard !started else { return }
                started = true
                if initial { change.run(from: value, initial: true) }
            }
            .onChange(of: change, perform: { [value] new in
                new.run(from: value, initial: false)
            })
    }
}

extension View {
    public func onChange<V: Equatable>(of value: V, initial: Bool = false,
                                       _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void) -> some View {
        modifier(CCOnChange(value: value, initial: initial, action: action))
    }
    public func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping () -> Void) -> some View {
        modifier(CCOnChange(value: value, initial: initial, action: { _, _ in action() }))
    }
}

// MARK: - onGeometryChange  (iOS 18, back-deployed only to 16 in source form)

struct CCGeometryWatch<T: Equatable>: View {
    let proxy: GeometryProxy
    let transform: (GeometryProxy) -> T
    let action: (T, T) -> Void
    @State private var last: T?
    var body: some View {
        let v = transform(proxy)
        Color.clear
            .onAppear { if last == nil { last = v; action(v, v) } }
            .onChange(of: v, perform: { new in action(last ?? new, new); last = new })
    }
}

extension View {
    public func onGeometryChange<T: Equatable>(for type: T.Type, of transform: @escaping (GeometryProxy) -> T,
                                              action: @escaping (_ oldValue: T, _ newValue: T) -> Void) -> some View {
        background(GeometryReader { p in CCGeometryWatch(proxy: p, transform: transform, action: action) })
    }
}

// scrollClipDisabled is a viewport property. A pager may request it twice
// (CGF 1ecd3bc / 1eced54). Keep the original UIKit value until the last
// requesting probe detaches, including when a modifier changes to false.
private final class CCScrollClip {
    private static let scopes = NSMapTable<UIScrollView, CCScrollClip>.weakToStrongObjects()
    private let original: Bool
    private var owners = Set<ObjectIdentifier>()

    private init(_ scroll: UIScrollView) { original = scroll.clipsToBounds }

    static func update(_ scroll: UIScrollView, owner: ObjectIdentifier, disabled: Bool) {
        if disabled {
            let scope = scopes.object(forKey: scroll) ?? CCScrollClip(scroll)
            if scope.owners.isEmpty { scopes.setObject(scope, forKey: scroll) }
            scope.owners.insert(owner)
            if scroll.clipsToBounds { scroll.clipsToBounds = false }
        } else if let scope = scopes.object(forKey: scroll),
                  scope.owners.remove(owner) != nil, scope.owners.isEmpty {
            scopes.removeObject(forKey: scroll)
            if !scroll.clipsToBounds { scroll.clipsToBounds = scope.original }
        }
    }
}

// MARK: - container-relative frames

// A scroll view proposes nil on its scrolling axis. Observe the system
// viewport *behind* the row. Returning a frame from the bounds transform
// itself makes the viewport depend on the row it is measuring on iOS 16.
private struct CCViewportPreference: PreferenceKey {
    static let defaultValue: CGSize? = nil
    static func reduce(value: inout CGSize?, nextValue: () -> CGSize?) {
        value = nextValue() ?? value
    }
}

private struct CCReportViewport: ViewModifier {
    let size: CGSize?
    func body(content: Content) -> some View {
        content.preference(key: CCViewportPreference.self, value: size)
    }
}

// A LazyHStack consults the page's ideal width during its very first
// measurement. The parent is proposed that width before a horizontal
// ScrollView replaces it with nil. Only retain it within this one pager.
private final class CCPageProposal {
    private(set) var width: CGFloat?
    let resolved: CGFloat?
    /// Paging was asked for on a view that only contains the scroll view, which may be narrower. Good for the first
    /// layout of a page, until the page has read the real viewport.
    let approximate: Bool
    /// How often the pager got another width.
    let turn: Int
    init(_ initial: CGFloat? = nil, approximate: Bool = false, turn: Int = 0) { width = initial; resolved = initial; self.approximate = approximate; self.turn = turn }
    func offer(_ value: CGFloat?) {
        guard resolved == nil else { return }
        if let value, value.isFinite, value > 0 { width = value }
    }
}
private struct CCPageProposalKey: EnvironmentKey {
    static var defaultValue: CCPageProposal? { nil }
}
private extension EnvironmentValues {
    var ccPageProposal: CCPageProposal? {
        get { self[CCPageProposalKey.self] }
        set { self[CCPageProposalKey.self] = newValue }
    }
}

extension EnvironmentValues {
    /// Changes when the pages of the pager around got another width. The LazyHStack of iOS 16 goes on estimating the
    /// pages it does not show with the old width, so the row has to be laid out anew.
    var ccPageTurn: Int { ccPageProposal?.turn ?? 0 }
}

private struct CCMeasurePager: Layout {
    let hint: CCPageProposal
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        hint.offer(proposal.width)
        var current = proposal
        // Measure and place the scroll view with the *same* width as its
        // rows. A wider viewport containing old narrow cells makes iOS 16
        // realize an extra cell and biases the offscreen length estimate.
        if let width = hint.resolved { current.width = width }
        var size = subviews[0].sizeThatFits(current)
        if let w = proposal.width, w.isFinite { size.width = w }
        return size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        hint.offer(bounds.width)
        var current = proposal
        if let width = hint.resolved { current.width = width }
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: current)
    }
    func spacing(subviews: Subviews, cache: inout ()) -> ViewSpacing { subviews[0].spacing }
}

// The 342 product carousel applies paging directly to the horizontal
// ScrollView. Do not infer a page width from a generic ancestor of an
// embedded scroll view (or from UIScreen).
private protocol CCPageScroll {
    var axes: Axis.Set { get }
}
extension ScrollView: CCPageScroll {}

// CollapsingHeaderPager (63e8408) puts paging on ValdiScrollViewportView, with the ScrollView inside.
private struct CCOfferPageWidth: Layout {
    let hint: CCPageProposal
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        hint.offer(proposal.width)
        return subviews.first?.sizeThatFits(proposal) ?? .zero
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        hint.offer(bounds.width)
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
    }
}

struct CCProvidePageWidth<Base: View>: View {
    let base: Base
    @State private var hint = CCPageProposal()
    @State private var around = CCPageProposal(approximate: true)
    private func resize(_ width: CGFloat) {
        guard width.isFinite, width > 0, width != hint.resolved else { return }
        hint = CCPageProposal(width, turn: hint.resolved == nil ? hint.turn : hint.turn + 1)
    }
    var body: some View {
        if (base as? CCPageScroll)?.axes == .horizontal {
            CCMeasurePager(hint: hint) { base.environment(\.ccPageProposal, hint) }
                // Invalidate the whole page set together on rotation. A
                // per-row update alone leaves stale LazyHStack estimates.
                .background(GeometryReader { proxy in
                    Color.clear.onAppear { resize(proxy.size.width) }
                        .onChange(of: proxy.size.width, perform: resize)
                })
        } else if base is CCPageScroll {
            base
        } else {
            CCOfferPageWidth(hint: around) { base.environment(\.ccPageProposal, around) }
        }
    }
}

private struct CCRelativeFrame: ViewModifier {
    let axes: Axis.Set
    let alignment: Alignment
    var fullPage = false
    let length: (CGFloat, Axis) -> CGFloat
    @Environment(\.ccPageProposal) private var pager
    @State private var extent: CGSize?

    private func resolve(_ value: CGFloat?, _ axis: Axis) -> CGFloat? {
        guard let value, value.isFinite, value > 0 else { return nil }
        let result = length(value, axis)
        return result.isFinite && result >= 0 ? result : nil
    }

    func body(content: Content) -> some View {
        let x = axes.contains(.horizontal), y = axes.contains(.vertical)
        let hint = fullPage && axes == .horizontal ? pager : nil
        let page = hint?.approximate == true ? extent?.width ?? hint?.width : hint?.width ?? extent?.width
        let width = x ? resolve(page, .horizontal) : nil
        let height = y ? resolve(extent?.height, .vertical) : nil
        // With both axes requested (CGF 2b0c798), a fixed-size inner
        // item otherwise limits the cross dimension of the reported
        // scroll bounds. Accept the finite proposal on that dimension.
        // The scrolling dimension still receives nil and uses the size
        // read above. Single-axis requests leave the other axis alone.
        let fill: CGFloat? = x && y ? .infinity : nil
        content.transformEnvironment(\.ccPageProposal) { if hint != nil { $0 = nil } }   // not for a pager inside this page
            .frame(width: width, height: height, alignment: alignment)
            .frame(maxWidth: fill, maxHeight: fill, alignment: alignment)
            .background {
                Color.clear.modifier(_ScrollViewBoundsModifier { bounds in
                    CCReportViewport(size: bounds?.size)
                }).allowsHitTesting(false)
            }
            .onPreferenceChange(CCViewportPreference.self) { new in
                guard let new else { extent = nil; return }
                // No offset tracking. Ignore a change on the unrequested axis.
                let size = CGSize(width: x ? new.width : 0, height: y ? new.height : 0)
                if size != extent { extent = size }
            }
            .transformPreference(CCViewportPreference.self) { $0 = nil }
    }
}

extension View {
    public func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center) -> some View {
        modifier(CCRelativeFrame(axes: axes, alignment: alignment, fullPage: true) { length, _ in length })
    }
    public func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center,
                                       _ length: @escaping (CGFloat, Axis) -> CGFloat) -> some View {
        modifier(CCRelativeFrame(axes: axes, alignment: alignment, length: length))
    }
    public func containerRelativeFrame(_ axes: Axis.Set, count: Int, span: Int = 1, spacing: CGFloat,
                                       alignment: Alignment = .center) -> some View {
        modifier(CCRelativeFrame(axes: axes, alignment: alignment) { length, _ in
            guard count > 0, span > 0 else { return length }
            let cell = (length - CGFloat(count - 1) * spacing) / CGFloat(count)
            return cell * CGFloat(span) + CGFloat(span - 1) * spacing
        })
    }
    public func focusEffectDisabled(_ disabled: Bool = true) -> some View { self }
    @ViewBuilder public func labelsVisibility(_ visibility: Visibility) -> some View {
        if visibility == .hidden { labelsHidden() } else { self }
    }
    public func scrollClipDisabled(_ disabled: Bool = true) -> some View {
        background(CCScrollProbe { hook in
            let id = ObjectIdentifier(hook)
            hook.onUpdate.append { CCScrollClip.update($0, owner: id, disabled: disabled) }
            hook.onDetach.append { CCScrollClip.update($0, owner: id, disabled: false) }
        })
    }
    public func scrollIndicatorsFlash(onAppear: Bool) -> some View { self }
    public func scrollTargetLayout(isEnabled: Bool = true) -> some View {
        CCScrollTargets(base: self, enabled: isEnabled)
    }
    public func onScrollVisibilityChange(threshold: Double = 0.5, _ action: @escaping (Bool) -> Void) -> some View {
        ccWatchVisibility(threshold, action)
    }

    public func toolbarVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        var v = AnyView(self)
        for b in bars { v = AnyView(v.toolbar(visibility, for: b)) }
        return v
    }
    public func toolbarBackgroundVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        var v = AnyView(self)
        for b in bars { v = AnyView(v.toolbarBackground(visibility, for: b)) }
        return v
    }

    public func popover<Content: View>(isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                       @ViewBuilder content: @escaping () -> Content) -> some View {
        popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor, arrowEdge: Edge.top, content: content)
    }
    public func popover<Item: Identifiable, Content: View>(item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                                          @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        popover(item: item, attachmentAnchor: attachmentAnchor, arrowEdge: Edge.top, content: content)
    }

    public func searchable(text: Binding<String>, isPresented: Binding<Bool>,
                           placement: SearchFieldPlacement = .automatic, prompt: Text? = nil) -> some View {
        background {
            CCSearchActivity16(presented: isPresented)
                .allowsHitTesting(false).accessibilityHidden(true)
        }.searchable(text: text, placement: placement, prompt: prompt)
    }

    public func navigationDestination<D: Hashable, C: View>(item: Binding<D?>,
                                                           @ViewBuilder destination: @escaping (D) -> C) -> some View {
        navigationDestination(isPresented: Binding(get: { item.wrappedValue != nil },
                                                   set: { if !$0 { item.wrappedValue = nil } })) {
            if let v = item.wrappedValue { destination(v) }
        }
    }
}

// iOS 17 names for the navigation bar item placements
extension ToolbarItemPlacement {
    public static var topBarLeading: ToolbarItemPlacement { .navigationBarLeading }
    public static var topBarTrailing: ToolbarItemPlacement { .navigationBarTrailing }
}

// iOS 18 CustomHoverEffect / View.hoverEffect(_:isEnabled:) (aliased to CC*). Hover is iPad-pointer only; no-op here.
public protocol CCCustomHoverEffect {}
public struct CCAutomaticHoverEffect: CCCustomHoverEffect { public init() {} }
extension CCCustomHoverEffect where Self == CCAutomaticHoverEffect {
    public static var automatic: CCAutomaticHoverEffect { CCAutomaticHoverEffect() }
}
extension View {
    public func hoverEffect<E: CCCustomHoverEffect>(_ effect: E, isEnabled: Bool = true) -> some View { self }
}

// ModifiedContent<_, AccessibilityAttachmentModifier> has its own copies of the isEnabled: overloads (iOS 17).
extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    @_disfavoredOverload
    public func accessibilityLabel<S: StringProtocol>(_ label: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityLabel(Text(label)) : self
    }
    public func accessibilityValue(_ valueDescription: Text, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityValue(valueDescription) : self
    }
    @_disfavoredOverload
    public func accessibilityValue<S: StringProtocol>(_ value: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityValue(Text(value)) : self
    }
}
