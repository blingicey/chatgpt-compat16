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

// A ScrollView proposes an unspecified length on its scrolling axis. Use
// its actual viewport, never the screen or the child's own proposed size.
private final class CCRelativeProbe: UIView {
    weak var scroll: UIScrollView?
    var report: ((CGSize?) -> Void)?
    private var watches: [NSKeyValueObservation] = []
    private var pending = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        watches.removeAll()
        scroll = nil
        guard window != nil else { return }
        var node = superview
        while let v = node, !(v is UIScrollView) { node = v.superview }
        if let s = node as? UIScrollView {
            scroll = s
            watches = [
                s.observe(\.bounds) { [weak self] s, _ in self?.checkSize(s) },
                s.observe(\.frame) { [weak self] s, _ in self?.checkSize(s) },
                s.observe(\.adjustedContentInset) { [weak self] _, _ in self?.schedule() }
            ]
        }
        schedule()
    }

    private var lastSize: CGSize?
    private func checkSize(_ s: UIScrollView) {
        if s.bounds.size != lastSize { schedule() }
    }

    fileprivate func schedule() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pending = false
            guard self.window != nil else { return }
            self.lastSize = self.scroll?.bounds.size
            self.report?(self.scroll.map { $0.bounds.inset(by: $0.adjustedContentInset).size })
        }
    }
}

private struct CCRelativeReader: UIViewRepresentable {
    @Binding var extent: CGSize?
    func makeUIView(context: Context) -> CCRelativeProbe {
        let v = CCRelativeProbe()
        v.isUserInteractionEnabled = false
        v.isHidden = true
        return v
    }
    func updateUIView(_ v: CCRelativeProbe, context: Context) {
        v.report = { size in if extent != size { extent = size } }
        v.schedule()
    }
    static func dismantleUIView(_ v: CCRelativeProbe, coordinator: ()) { v.report = nil }
}

private struct CCRelativeFrame: ViewModifier {
    let axes: Axis.Set
    let alignment: Alignment
    let length: (CGFloat, Axis) -> CGFloat
    @State private var extent: CGSize?

    private func resolve(_ value: CGFloat?, _ axis: Axis) -> CGFloat? {
        guard let value, value.isFinite, value > 0 else { return nil }
        let result = length(value, axis)
        return result.isFinite && result >= 0 ? result : nil
    }
    func body(content: Content) -> some View {
        content.frame(width: axes.contains(.horizontal) ? resolve(extent?.width, .horizontal) : nil,
                      height: axes.contains(.vertical) ? resolve(extent?.height, .vertical) : nil,
                      alignment: alignment)
            .background(CCRelativeReader(extent: $extent))
    }
}

extension View {
    // Kept at natural size. Sizing from the enclosing scroll view (CCRelativeFrame) is switched off:
    // a ScrollView on iOS 16 takes its cross-axis size from its content, so the measured size can feed
    // back into itself, and lazy rows would resize one frame after every reuse. ccContainerRelativeFrame
    // keeps the implementation reachable for its self-test.
    public func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center) -> some View { self }
    func ccContainerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center) -> some View {
        modifier(CCRelativeFrame(axes: axes, alignment: alignment) { length, _ in length })
    }
    public func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center,
                                       _ length: @escaping (CGFloat, Axis) -> CGFloat) -> some View { self }
    func ccContainerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center,
                                  _ length: @escaping (CGFloat, Axis) -> CGFloat) -> some View {
        modifier(CCRelativeFrame(axes: axes, alignment: alignment, length: length))
    }
    public func containerRelativeFrame(_ axes: Axis.Set, count: Int, span: Int = 1, spacing: CGFloat,
                                       alignment: Alignment = .center) -> some View { self }
    func ccContainerRelativeFrame(_ axes: Axis.Set, count: Int, span: Int = 1, spacing: CGFloat,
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
