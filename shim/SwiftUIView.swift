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

struct CCOnChange<V: Equatable>: ViewModifier {
    let value: V
    let initial: Bool
    let action: (V, V) -> Void
    @State private var old: V?
    func body(content: Content) -> some View {
        content
            .onAppear {
                if old == nil { old = value; if initial { action(value, value) } }
            }
            .onChange(of: value, perform: { new in
                let prev = old ?? new
                old = new
                action(prev, new)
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
    public func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center) -> some View {
        modifier(CCRelativeFrame(axes: axes, alignment: alignment) { length, _ in length })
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
    public func scrollClipDisabled(_ disabled: Bool = true) -> some View { self }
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
        background(CCSearchPresentation(request: isPresented.wrappedValue, binding: isPresented))
            .searchable(text: text, placement: placement, prompt: prompt)
    }

    public func navigationDestination<D: Hashable, C: View>(item: Binding<D?>,
                                                           @ViewBuilder destination: @escaping (D) -> C) -> some View {
        navigationDestination(isPresented: Binding(get: { item.wrappedValue != nil },
                                                   set: { if !$0 { item.wrappedValue = nil } })) {
            if let v = item.wrappedValue { destination(v) }
        }
    }
}

// Observe only the native search controller on this navigation item.
// Keep SwiftUI's delegate and editing pipeline intact.
private final class CCSearchAnchor: UIView {
    var binding: Binding<Bool>?
    var requested: Bool?
    var revision = 0
    weak var observed: UISearchController?
    var observation: NSKeyValueObservation?

    func current() -> UISearchController? {
        var node: UIResponder? = self
        while window != nil, let parent = node?.next {
            if let vc = parent as? UIViewController, let search = vc.navigationItem.searchController {
                guard vc.navigationController?.topViewController === vc else { return nil }
                return search
            }
            node = parent
        }
        return nil
    }

    // Updating SwiftUI while its controller is presenting can cause
    // UIKit to dismiss the same search field in the next layout pass.
    func sync(_ search: UISearchController, token: Int, attempt: Int = 0) {
        guard revision == token, observed === search, current() === search,
              let binding, binding.wrappedValue == requested,
              search.isActive != requested else { return }
        if search.isBeingPresented || search.isBeingDismissed {
            // A controller can already be transitioning before UIKit
            // exposes its coordinator. Bound the wait and drop stale work.
            guard attempt < 20 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) { [weak self, weak search] in
                if let search { self?.sync(search, token: token, attempt: attempt + 1) }
            }
            return
        }
        // Only SwiftUI's update may advance the rendered request. The
        // binding setter can reject, defer or transform a proposed edit.
        binding.wrappedValue = search.isActive
    }

    func connect(_ token: Int, command: Bool?, attempt: Int = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0 : 0.1)) { [weak self] in
            guard let self, token == self.revision else { return }
            guard let search = self.current() else {
                if attempt < 4 { self.connect(token, command: command, attempt: attempt + 1) }
                return
            }
            if self.observed !== search {
                self.observed = search
                self.observation = search.observe(\.isActive) { [weak self] sc, _ in
                    guard let token = self?.revision else { return }
                    DispatchQueue.main.async { [weak self, weak sc] in
                        if let sc { self?.sync(sc, token: token) }
                    }
                }
            }
            if let command, command == self.binding?.wrappedValue, search.isActive != command {
                if search.isBeingPresented || search.isBeingDismissed {
                    if attempt < 4 { self.connect(token, command: command, attempt: attempt + 1) }
                    return
                }
                search.isActive = command
            }
        }
    }
}
private struct CCSearchPresentation: UIViewRepresentable {
    let request: Bool
    let binding: Binding<Bool>
    func makeUIView(context: Context) -> CCSearchAnchor {
        let v = CCSearchAnchor()
        v.isUserInteractionEnabled = false
        v.isHidden = true
        return v
    }
    func updateUIView(_ v: CCSearchAnchor, context: Context) {
        v.binding = binding
        let old = v.requested
        if old != request {
            v.requested = request
            v.revision &+= 1
            v.connect(v.revision, command: old == nil && !request ? nil : request)
        }
    }
    static func dismantleUIView(_ v: CCSearchAnchor, coordinator: ()) {
        v.revision &+= 1
        v.observation = nil
        v.binding = nil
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
