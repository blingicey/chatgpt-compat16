// iOS 17/18 scroll APIs (stand-ins CC<Name>, auto-aliased by tools/aliases.py). iOS 16 SwiftUI exposes none
// of this, so the modifiers find the UIScrollView behind the SwiftUI ScrollView (an invisible background
// probe) and work on it directly: geometry / phase callbacks, programmatic positions, paging, content margins,
// default anchors. Matching is by symbol name, so signatures follow the SDK interface exactly.
import SwiftUI
import UIKit

// MARK: - value types

public struct CCScrollGeometry: Equatable, Sendable {
    public var contentOffset: CGPoint
    public var contentSize: CGSize
    public var contentInsets: EdgeInsets
    public var containerSize: CGSize
    public var visibleRect: CGRect { CGRect(origin: contentOffset, size: containerSize) }
    public var bounds: CGRect {
        CGRect(x: -contentInsets.leading, y: -contentInsets.top,
               width: containerSize.width, height: containerSize.height)
    }
    init(_ s: UIScrollView) {
        let i = s.adjustedContentInset
        contentOffset = s.contentOffset
        contentSize = s.contentSize
        contentInsets = EdgeInsets(top: i.top, leading: i.left, bottom: i.bottom, trailing: i.right)
        containerSize = s.bounds.size
    }
    init() { contentOffset = .zero; contentSize = .zero; contentInsets = EdgeInsets(); containerSize = .zero }
}

@frozen public enum CCScrollPhase: Equatable {
    case idle
    case tracking
    case interacting
    case decelerating
    case animating
    public var isScrolling: Bool { self != .idle }
}

public struct CCScrollPhaseChangeContext {
    let _geometry: CCScrollGeometry
    let _velocity: CGVector?
    public var geometry: CCScrollGeometry { _geometry }
    public var velocity: CGVector? { _velocity }
}

public struct CCScrollPosition: Sendable, Equatable {
    enum Target: Equatable, @unchecked Sendable {
        case none
        case id(AnyHashable, UnitPoint?)
        case edge(Edge)
        case point(CGPoint)
        case x(CGFloat)
        case y(CGFloat)
    }
    var target: Target = .none
    var userPositioned = false
    var serial = 0                       // bumped on every programmatic scrollTo, so repeats still apply

    public init(id: some Hashable & Sendable, anchor: UnitPoint? = nil) { target = .id(AnyHashable(id), anchor); rawID = id }
    public init(idType: (some Hashable & Sendable).Type = Never.self) {}
    public init(idType: (some Hashable & Sendable).Type = Never.self, edge: Edge) { target = .edge(edge) }
    public init(idType: (some Hashable & Sendable).Type = Never.self, point: CGPoint) { target = .point(point) }
    public init(idType: (some Hashable & Sendable).Type = Never.self, x: CGFloat, y: CGFloat) { target = .point(CGPoint(x: x, y: y)) }
    public init(idType: (some Hashable & Sendable).Type = Never.self, x: CGFloat) { target = .x(x) }
    public init(idType: (some Hashable & Sendable).Type = Never.self, y: CGFloat) { target = .y(y) }

    mutating func set(_ t: Target) { target = t; userPositioned = false; serial &+= 1 }
    public mutating func scrollTo(id: some Hashable & Sendable, anchor: UnitPoint? = nil) { set(.id(AnyHashable(id), anchor)); rawID = id }
    public mutating func scrollTo(edge: Edge) { set(.edge(edge)) }
    public mutating func scrollTo(point: CGPoint) { set(.point(point)) }
    public mutating func scrollTo(x: CGFloat, y: CGFloat) { set(.point(CGPoint(x: x, y: y))) }
    public mutating func scrollTo(x: CGFloat) { set(.x(x)) }
    public mutating func scrollTo(y: CGFloat) { set(.y(y)) }

    var rawID: (any Hashable & Sendable)?
    public var isPositionedByUser: Bool {
        get { userPositioned }
        set { userPositioned = newValue }
    }
    public var edge: Edge? { if case .edge(let e) = target { return e }; return nil }
    public var point: CGPoint? { if case .point(let p) = target { return p }; return nil }
    public var viewID: (any Hashable & Sendable)? {
        if case .id = target { return rawID }
        return nil
    }
    public func viewID<T>(type: T.Type) -> T? where T: Hashable, T: Sendable {
        if case .id(let h, _) = target { return h.base as? T }
        return nil
    }
    public static func == (lhs: CCScrollPosition, rhs: CCScrollPosition) -> Bool {
        lhs.target == rhs.target && lhs.userPositioned == rhs.userPositioned && lhs.serial == rhs.serial
    }
}

public struct CCContentMarginPlacement {
    let kind: Int   // 0 automatic, 1 scrollContent, 2 scrollIndicators
    public static var automatic: CCContentMarginPlacement { .init(kind: 0) }
    public static var scrollContent: CCContentMarginPlacement { .init(kind: 1) }
    public static var scrollIndicators: CCContentMarginPlacement { .init(kind: 2) }
}

public struct CCScrollAnchorRole: Hashable, Sendable {
    let kind: Int   // 0 initialOffset, 1 sizeChanges, 2 alignment
    public static var initialOffset: CCScrollAnchorRole { .init(kind: 0) }
    public static var sizeChanges: CCScrollAnchorRole { .init(kind: 1) }
    public static var alignment: CCScrollAnchorRole { .init(kind: 2) }
}

// MARK: - scroll target behaviors

public struct CCScrollTarget: Hashable {
    public var rect: CGRect
    public var anchor: UnitPoint?
    public func hash(into h: inout Hasher) {
        h.combine(rect.origin.x); h.combine(rect.origin.y); h.combine(rect.size.width); h.combine(rect.size.height)
        h.combine(anchor?.x); h.combine(anchor?.y)
    }
}

@dynamicMemberLookup public struct CCScrollTargetBehaviorContext {
    let _original: CCScrollTarget
    let _velocity: CGVector
    let _contentSize: CGSize
    let _containerSize: CGSize
    let _axes: Axis.Set
    let _env: EnvironmentValues
    public var originalTarget: CCScrollTarget { _original }
    public var velocity: CGVector { _velocity }
    public var contentSize: CGSize { _contentSize }
    public var containerSize: CGSize { _containerSize }
    public var axes: Axis.Set { _axes }
    public subscript<T>(dynamicMember keyPath: KeyPath<EnvironmentValues, T>) -> T { _env[keyPath: keyPath] }
}

public struct CCScrollTargetBehaviorProperties: Equatable, Sendable {
    public var limitsScrolls: Bool = false
    public init() {}
}

public struct CCScrollTargetBehaviorPropertiesContext {
    let _env: EnvironmentValues
    let _axes: Axis.Set
    public var environment: EnvironmentValues { _env }
    public var axes: Axis.Set { _axes }
}

public struct CC_ScrollTargetBehaviorEnvironmentContext {}

public protocol CCScrollTargetBehavior {
    func updateTarget(_ target: inout CCScrollTarget, context: Self.TargetContext)
    func properties(context: Self.PropertiesContext) -> Self.Properties
    typealias TargetContext = CCScrollTargetBehaviorContext
    typealias Properties = CCScrollTargetBehaviorProperties
    typealias PropertiesContext = CCScrollTargetBehaviorPropertiesContext
    static func _makeInputs(_ behavior: _GraphValue<Self>, inputs: inout _ViewInputs)
    func _updateEnvironment(_ env: inout EnvironmentValues, context: CC_ScrollTargetBehaviorEnvironmentContext)
}
extension CCScrollTargetBehavior {
    public static func _makeInputs(_ behavior: _GraphValue<Self>, inputs: inout _ViewInputs) {}
    public func _updateEnvironment(_ env: inout EnvironmentValues, context: CC_ScrollTargetBehaviorEnvironmentContext) {}
    public func properties(context: Self.PropertiesContext) -> Self.Properties { CCScrollTargetBehaviorProperties() }
}
extension CCScrollTargetBehavior where Self == CCPagingScrollTargetBehavior {
    public static var paging: CCPagingScrollTargetBehavior { .init() }
}
extension CCScrollTargetBehavior where Self == CCViewAlignedScrollTargetBehavior {
    public static var viewAligned: CCViewAlignedScrollTargetBehavior { .init() }
    public static func viewAligned(limitBehavior: CCViewAlignedScrollTargetBehavior.LimitBehavior) -> Self { .init(limitBehavior: limitBehavior) }
}

public struct CCViewAlignedScrollTargetBehavior: CCScrollTargetBehavior {
    public struct LimitBehavior {
        let kind: Int
        public static var automatic: LimitBehavior { .init(kind: 0) }
        public static var always: LimitBehavior { .init(kind: 1) }
        public static var alwaysByFew: LimitBehavior { .init(kind: 2) }
        public static var alwaysByOne: LimitBehavior { .init(kind: 3) }
        public static var never: LimitBehavior { .init(kind: 4) }
    }
    let limitBehavior: LimitBehavior
    public init(limitBehavior: LimitBehavior = .automatic) { self.limitBehavior = limitBehavior }
    public func updateTarget(_ target: inout CCScrollTarget, context: TargetContext) {}
    public static func _makeInputs(_ behavior: _GraphValue<CCViewAlignedScrollTargetBehavior>, inputs: inout _ViewInputs) {}
}

public struct CCPagingScrollTargetBehavior: CCScrollTargetBehavior {
    public init() {}
    public func updateTarget(_ target: inout CCScrollTarget, context: TargetContext) {}
    public static func _makeInputs(_ behavior: _GraphValue<CCPagingScrollTargetBehavior>, inputs: inout _ViewInputs) {}
}

// MARK: - the UIScrollView hook

/// Finds the UIScrollView whose frame matches the probe (a background of the SwiftUI ScrollView) and
/// reports its geometry / phase changes.
final class CCScrollHook: NSObject {
    weak var scrollView: UIScrollView?
    var onGeometry: [(UIScrollView) -> Void] = []
    var onPhase: [(CCScrollPhase, CCScrollPhase, CCScrollPhaseChangeContext) -> Void] = []
    var onAttach: [(UIScrollView) -> Void] = []
    var onUserScroll: [() -> Void] = []
    private var observations: [NSKeyValueObservation] = []
    private(set) var phase: CCScrollPhase = .idle
    private var link: CADisplayLink?

    func attach(_ s: UIScrollView) {
        guard s !== scrollView else { return }
        detach()
        scrollView = s
        observations.append(s.observe(\.contentOffset, options: [.new]) { [weak self] v, _ in self?.changed(v) })
        observations.append(s.observe(\.contentSize, options: [.new]) { [weak self] v, _ in self?.changed(v) })
        observations.append(s.observe(\.bounds, options: [.new]) { [weak self] v, _ in self?.changed(v) })
        s.panGestureRecognizer.addTarget(self, action: #selector(pan(_:)))
        for f in onAttach { f(s) }
        changed(s)
    }
    func detach() {
        observations.forEach { $0.invalidate() }; observations = []
        scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(pan(_:)))
        link?.invalidate(); link = nil
        scrollView = nil
    }
    deinit { observations.forEach { $0.invalidate() }; link?.invalidate() }

    private func changed(_ s: UIScrollView) { for f in onGeometry { f(s) } }

    private func setPhase(_ p: CCScrollPhase, velocity: CGVector? = nil) {
        guard p != phase, let s = scrollView else { return }
        let old = phase; phase = p
        let ctx = CCScrollPhaseChangeContext(_geometry: CCScrollGeometry(s), _velocity: velocity)
        for f in onPhase { f(old, p, ctx) }
    }
    @objc private func pan(_ g: UIPanGestureRecognizer) {
        guard let s = scrollView else { return }
        switch g.state {
        case .began:
            setPhase(.interacting)
            for f in onUserScroll { f() }
        case .ended, .cancelled, .failed:
            let v = g.velocity(in: s)
            if s.isDecelerating {
                setPhase(.decelerating, velocity: CGVector(dx: -v.x, dy: -v.y))
                link?.invalidate()
                let l = CADisplayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); link = l
            } else { link?.invalidate(); link = nil; setPhase(.idle) }
        default: break
        }
    }
    @objc private func tick() {
        if let s = scrollView, s.isDecelerating || s.isDragging { return }
        link?.invalidate(); link = nil; setPhase(.idle)
    }

    /// Scroll to a target position (programmatic scroll).
    func scroll(to t: CCScrollPosition.Target, animated: Bool) {
        guard let s = scrollView else { return }
        let i = s.adjustedContentInset
        let minY = -i.top, maxY = max(minY, s.contentSize.height + i.bottom - s.bounds.height)
        let minX = -i.left, maxX = max(minX, s.contentSize.width + i.right - s.bounds.width)
        var p = s.contentOffset
        switch t {
        case .edge(.top): p.y = minY
        case .edge(.bottom): p.y = maxY
        case .edge(.leading): p.x = minX
        case .edge(.trailing): p.x = maxX
        case .point(let q): p = CGPoint(x: min(max(q.x, minX), maxX), y: min(max(q.y, minY), maxY))
        case .x(let x): p.x = min(max(x, minX), maxX)
        case .y(let y): p.y = min(max(y, minY), maxY)
        default: return
        }
        if p != s.contentOffset { s.setContentOffset(p, animated: animated) }
    }
}

private func ccRectDistance(_ a: CGRect, _ b: CGRect) -> CGFloat {
    abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height)
}

final class CCScrollProbeView: UIView {
    let hook: CCScrollHook
    init(hook: CCScrollHook) { self.hook = hook; super.init(frame: .zero); isUserInteractionEnabled = false; isHidden = true }
    required init?(coder: NSCoder) { nil }
    private var tries = 0
    override func didMoveToWindow() { super.didMoveToWindow(); tries = 0; setNeedsLayout() }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let w = window else { return }
        if let s = hook.scrollView, s.window === w { return }      // attached: keep it (frames differ by safe area / keyboard)
        if let s = find(in: w) { tries = 0; hook.attach(s); return }
        guard tries < 20 else { return }                            // bounded retries with backoff, never spin the runloop
        tries += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(tries)) { [weak self] in self?.setNeedsLayout() }
    }
    // Nearest ancestor first; candidate = scroll view we are not inside, best intersection-over-union with us.
    private func find(in w: UIWindow) -> UIScrollView? {
        let me = convert(bounds, to: w)
        guard me.width > 0, me.height > 0 else { return nil }
        var best: (UIScrollView, CGFloat)?
        func walk(_ v: UIView, _ depth: Int) {
            if let s = v as? UIScrollView, !(s is UITextView), !isDescendant(of: s) {
                let f = s.superview?.convert(s.frame, to: w) ?? .zero   // frame, not bounds: ignore content offset
                let i = f.intersection(me)
                if !i.isNull, i.width > 0, i.height > 0 {
                    let iou = i.width * i.height / (f.width * f.height + me.width * me.height - i.width * i.height)
                    if best == nil || iou > best!.1 { best = (s, iou) }
                }
                return                                              // scroll views inside a candidate are its content
            }
            if depth < 40 { for c in v.subviews { walk(c, depth + 1) } }
        }
        var root = superview
        for _ in 0..<12 {
            guard let r = root else { break }
            best = nil
            walk(r, 0)
            if let b = best, b.1 > 0.25 { return b.0 }
            root = r.superview
        }
        return nil
    }
}

struct CCScrollProbe: UIViewRepresentable {
    let configure: (CCScrollHook) -> Void
    func makeCoordinator() -> CCScrollHook { CCScrollHook() }
    func makeUIView(context: Context) -> CCScrollProbeView {
        configure(context.coordinator)
        return CCScrollProbeView(hook: context.coordinator)
    }
    func updateUIView(_ v: CCScrollProbeView, context: Context) {}
    static func dismantleUIView(_ v: CCScrollProbeView, coordinator: CCScrollHook) { coordinator.detach() }
}

// MARK: - modifiers

struct CCScrollGeometryModifier<T: Equatable>: ViewModifier {
    let transform: (CCScrollGeometry) -> T
    let action: (T, T) -> Void
    final class Box { var last: T?; var transform: ((CCScrollGeometry) -> T)?; var action: ((T, T) -> Void)? }
    @State private var box = Box()
    func body(content: Content) -> some View {
        box.transform = transform; box.action = action
        let b = box
        return content.background(CCScrollProbe { hook in
            hook.onGeometry.append { s in
                guard let tf = b.transform else { return }
                let v = tf(CCScrollGeometry(s))
                if let old = b.last { if old != v { b.last = v; b.action?(old, v) } } else { b.last = v }
            }
        })
    }
}

struct CCScrollPhaseModifier: ViewModifier {
    let action: (CCScrollPhase, CCScrollPhase, CCScrollPhaseChangeContext) -> Void
    final class Box { var action: ((CCScrollPhase, CCScrollPhase, CCScrollPhaseChangeContext) -> Void)? }
    @State private var box = Box()
    func body(content: Content) -> some View {
        box.action = action
        let b = box
        return content.background(CCScrollProbe { hook in hook.onPhase.append { o, n, c in b.action?(o, n, c) } })
    }
}

struct CCScrollPositionModifier: ViewModifier {
    @Binding var position: CCScrollPosition
    let anchor: UnitPoint?
    final class Box { weak var hook: CCScrollHook?; var applied = -1; var writeBack: (() -> Void)? }
    @State private var box = Box()
    func body(content: Content) -> some View {
        let b = box
        b.writeBack = { [binding = $position] in
            var p = binding.wrappedValue
            if !p.userPositioned { p.userPositioned = true; p.target = .none; binding.wrappedValue = p }
        }
        return ScrollViewReader { proxy in
            content
                .background(CCScrollProbe { hook in
                    b.hook = hook
                    hook.onUserScroll.append { b.writeBack?() }
                    hook.onAttach.append { _ in DispatchQueue.main.async { apply(proxy, b, animated: false) } }
                })
                .onChange(of: position) { _ in apply(proxy, b, animated: true) }
        }
    }
    private func apply(_ proxy: ScrollViewProxy, _ b: Box, animated: Bool) {
        guard b.applied != position.serial || !animated else { return }
        b.applied = position.serial
        switch position.target {
        case .none: break
        case .id(let id, let a):
            if animated { withAnimation { proxy.scrollTo(id, anchor: a ?? anchor) } } else { proxy.scrollTo(id, anchor: a ?? anchor) }
        default: b.hook?.scroll(to: position.target, animated: animated)
        }
    }
}

struct CCScrollIDModifier<ID: Hashable>: ViewModifier {
    @Binding var id: ID?
    let anchor: UnitPoint?
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: id) { new in
                if let new { withAnimation { proxy.scrollTo(new, anchor: anchor) } }
            }
        }
    }
}

struct CCHookModifier: ViewModifier {
    let configure: (CCScrollHook) -> Void
    func body(content: Content) -> some View { content.background(CCScrollProbe(configure: configure)) }
}

/// defaultScrollAnchor: initial offset + keep pinned to the anchored edge while content grows.
final class CCAnchorState { var didInitial = false; var lastSize: CGSize = .zero; var pinned = true }
struct CCDefaultAnchorModifier: ViewModifier {
    let anchor: UnitPoint?
    let roles: Set<Int>
    @State private var state = CCAnchorState()
    func body(content: Content) -> some View {
        let st = state, anchor = anchor, roles = roles
        return content.background(CCScrollProbe { hook in
            hook.onGeometry.append { [weak hook] s in
                guard let a = anchor, let hook else { return }
                let i = s.adjustedContentInset
                let maxY = max(-i.top, s.contentSize.height + i.bottom - s.bounds.height)
                let target = -i.top + (maxY + i.top) * a.y
                if s.contentSize.height > 0, !st.didInitial, roles.contains(0) {
                    st.didInitial = true; st.lastSize = s.contentSize
                    if abs(s.contentOffset.y - target) > 0.5 { s.contentOffset.y = target }
                    return
                }
                if s.contentSize != st.lastSize {
                    let grew = s.contentSize.height != st.lastSize.height
                    st.lastSize = s.contentSize
                    if grew, roles.contains(1), st.pinned, !s.isTracking, a.y >= 0.999 { hook.scroll(to: .edge(.bottom), animated: false) }
                } else if s.isTracking || s.isDecelerating {
                    st.pinned = a.y >= 0.999 ? s.contentOffset.y >= maxY - 4 : false
                }
            }
        })
    }
}

/// contentMargins: added on top of whatever inset SwiftUI already applies (we remember our share).
final class CCMarginState { var applied = UIEdgeInsets.zero; var indicators = UIEdgeInsets.zero }
struct CCContentMarginsModifier: ViewModifier {
    let insets: UIEdgeInsets
    let placement: Int
    @State private var state = CCMarginState()
    func body(content: Content) -> some View {
        let st = state, insets = insets, placement = placement
        return content.background(CCScrollProbe { hook in
            hook.onAttach.append { s in
                if placement != 2 {
                    var c = s.contentInset
                    c.top += insets.top - st.applied.top; c.left += insets.left - st.applied.left
                    c.bottom += insets.bottom - st.applied.bottom; c.right += insets.right - st.applied.right
                    s.contentInset = c; st.applied = insets
                }
                if placement != 1 {
                    var v = s.verticalScrollIndicatorInsets
                    v.top += insets.top - st.indicators.top; v.bottom += insets.bottom - st.indicators.bottom
                    s.verticalScrollIndicatorInsets = v; st.indicators = insets
                }
            }
        })
    }
}

private func ccUIInsets(_ edges: Edge.Set, _ v: EdgeInsets) -> UIEdgeInsets {
    UIEdgeInsets(top: edges.contains(.top) ? v.top : 0, left: edges.contains(.leading) ? v.leading : 0,
                 bottom: edges.contains(.bottom) ? v.bottom : 0, right: edges.contains(.trailing) ? v.trailing : 0)
}

extension View {
    public func onScrollGeometryChange<T>(for type: T.Type, of transform: @escaping (CCScrollGeometry) -> T,
                                          action: @escaping (_ oldValue: T, _ newValue: T) -> Void) -> some View where T: Equatable {
        modifier(CCScrollGeometryModifier(transform: transform, action: action))
    }
    public func onScrollPhaseChange(_ action: @escaping (_ oldPhase: CCScrollPhase, _ newPhase: CCScrollPhase, _ context: CCScrollPhaseChangeContext) -> Void) -> some View {
        modifier(CCScrollPhaseModifier(action: action))
    }
    public func onScrollPhaseChange(_ action: @escaping (_ oldPhase: CCScrollPhase, _ newPhase: CCScrollPhase) -> Void) -> some View {
        modifier(CCScrollPhaseModifier(action: { o, n, _ in action(o, n) }))
    }
    // iOS 16 has no cheap per-child visibility tracking; the callback is never fired.
    public func onScrollTargetVisibilityChange<ID>(idType: ID.Type, threshold: Double = 0.5, _ action: @escaping ([ID]) -> Void) -> some View where ID: Hashable {
        self
    }
    public func scrollPosition(_ position: Binding<CCScrollPosition>, anchor: UnitPoint? = nil) -> some View {
        modifier(CCScrollPositionModifier(position: position, anchor: anchor))
    }
    public func scrollPosition(id: Binding<(some Hashable)?>, anchor: UnitPoint? = nil) -> some View {
        modifier(CCScrollIDModifier(id: id, anchor: anchor))
    }
    public func scrollTargetBehavior(_ behavior: some CCScrollTargetBehavior) -> some View {
        let paging = behavior is CCPagingScrollTargetBehavior
        return modifier(CCHookModifier { hook in hook.onAttach.append { s in if paging { s.isPagingEnabled = true } } })
    }
    public func contentMargins(_ edges: Edge.Set = .all, _ insets: EdgeInsets, for placement: CCContentMarginPlacement = .automatic) -> some View {
        modifier(CCContentMarginsModifier(insets: ccUIInsets(edges, insets), placement: placement.kind))
    }
    public func contentMargins(_ edges: Edge.Set = .all, _ length: CGFloat?, for placement: CCContentMarginPlacement = .automatic) -> some View {
        let l = length ?? 16
        return modifier(CCContentMarginsModifier(insets: ccUIInsets(edges, EdgeInsets(top: l, leading: l, bottom: l, trailing: l)), placement: placement.kind))
    }
    public func contentMargins(_ length: CGFloat, for placement: CCContentMarginPlacement = .automatic) -> some View {
        modifier(CCContentMarginsModifier(insets: UIEdgeInsets(top: length, left: length, bottom: length, right: length), placement: placement.kind))
    }
    public func defaultScrollAnchor(_ anchor: UnitPoint?, for role: CCScrollAnchorRole) -> some View {
        modifier(CCDefaultAnchorModifier(anchor: anchor, roles: [role.kind]))
    }
    public func defaultScrollAnchor(_ anchor: UnitPoint?) -> some View {
        modifier(CCDefaultAnchorModifier(anchor: anchor, roles: [0, 1, 2]))
    }
}

// MARK: - VisualEffect / scrollTransition

public protocol CCVisualEffect: Sendable, Animatable {
    static func _makeVisualEffect(effect: _GraphValue<Self>, inputs: _ViewInputs,
                                  body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs
}
extension CCVisualEffect {
    public static func _makeVisualEffect(effect: _GraphValue<Self>, inputs: _ViewInputs,
                                         body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
        fatalError("GPTCompat16: VisualEffect is applied by the stand-in modifiers, not by the view graph")
    }
}

/// Internal: how one of our effects is applied to a view.
protocol CCVisualEffectApplying { func ccApply(_ v: AnyView) -> AnyView }

public struct CCEmptyVisualEffect: CCVisualEffect, CCVisualEffectApplying {
    public init() {}
    public typealias AnimatableData = EmptyAnimatableData
    public var animatableData: EmptyAnimatableData { get { .init() } set {} }
    func ccApply(_ v: AnyView) -> AnyView { v }
}

/// A chain of plain view modifiers recorded by the VisualEffect builder functions.
public struct CCVisualEffectChain: CCVisualEffect, CCVisualEffectApplying, @unchecked Sendable {
    let base: any CCVisualEffectApplying
    let step: (AnyView) -> AnyView
    public typealias AnimatableData = EmptyAnimatableData
    public var animatableData: EmptyAnimatableData { get { .init() } set {} }
    func ccApply(_ v: AnyView) -> AnyView { step(base.ccApply(v)) }
}

private func ccChain(_ e: some CCVisualEffect, _ f: @escaping (AnyView) -> AnyView) -> CCVisualEffectChain {
    CCVisualEffectChain(base: (e as? CCVisualEffectApplying) ?? CCEmptyVisualEffect(), step: f)
}

extension CCVisualEffect {
    public func offset(_ offset: CGSize) -> some CCVisualEffect { ccChain(self) { AnyView($0.offset(offset)) } }
    public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some CCVisualEffect { ccChain(self) { AnyView($0.offset(x: x, y: y)) } }
    public func scaleEffect(_ scale: CGSize, anchor: UnitPoint = .center) -> some CCVisualEffect { ccChain(self) { AnyView($0.scaleEffect(scale, anchor: anchor)) } }
    public func scaleEffect(_ scale: CGFloat, anchor: UnitPoint = .center) -> some CCVisualEffect { ccChain(self) { AnyView($0.scaleEffect(scale, anchor: anchor)) } }
    public func scaleEffect(x: CGFloat = 1.0, y: CGFloat = 1.0, anchor: UnitPoint = .center) -> some CCVisualEffect { ccChain(self) { AnyView($0.scaleEffect(x: x, y: y, anchor: anchor)) } }
    public func opacity(_ opacity: Double) -> some CCVisualEffect { ccChain(self) { AnyView($0.opacity(opacity)) } }
    public func blur(radius: CGFloat, opaque: Bool = false) -> some CCVisualEffect { ccChain(self) { AnyView($0.blur(radius: radius, opaque: opaque)) } }
    public func rotationEffect(_ angle: Angle, anchor: UnitPoint = .center) -> some CCVisualEffect { ccChain(self) { AnyView($0.rotationEffect(angle, anchor: anchor)) } }
    public func brightness(_ amount: Double) -> some CCVisualEffect { ccChain(self) { AnyView($0.brightness(amount)) } }
    public func saturation(_ amount: Double) -> some CCVisualEffect { ccChain(self) { AnyView($0.saturation(amount)) } }
    public func grayscale(_ amount: Double) -> some CCVisualEffect { ccChain(self) { AnyView($0.grayscale(amount)) } }
    public func transformEffect(_ transform: CGAffineTransform) -> some CCVisualEffect { ccChain(self) { AnyView($0.transformEffect(transform)) } }
}

@frozen public enum CCScrollTransitionPhase: Hashable {
    case topLeading
    case identity
    case bottomTrailing
    public var isIdentity: Bool { self == .identity }
    public var value: Double {
        switch self { case .topLeading: return -1; case .identity: return 0; case .bottomTrailing: return 1 }
    }
}

public struct CCScrollTransitionConfiguration {
    public struct Threshold {
        let amount: Double
        public static let visible = Threshold(amount: 0)
        public static let hidden = Threshold(amount: 1)
        public static var centered: Threshold { Threshold(amount: 0.5) }
        public static func visible(_ amount: Double) -> Threshold { Threshold(amount: amount) }
        public func interpolated(towards other: Threshold, amount: Double) -> Threshold {
            Threshold(amount: self.amount + (other.amount - self.amount) * amount)
        }
        public func inset(by distance: Double) -> Threshold { self }
    }
    public static func animated(_ animation: Animation = .default) -> CCScrollTransitionConfiguration { .init() }
    public static let animated = CCScrollTransitionConfiguration()
    public static func interactive(timingCurve: CCUnitCurve = .easeInOut) -> CCScrollTransitionConfiguration { .init() }
    public static let interactive = CCScrollTransitionConfiguration()
    public static let identity = CCScrollTransitionConfiguration()
    public func animation(_ animation: Animation) -> CCScrollTransitionConfiguration { self }
    public func threshold(_ threshold: Threshold) -> CCScrollTransitionConfiguration { self }
}

/// visualEffect needs the view's own GeometryProxy: read it in a background GeometryReader.
struct CCProxyKey: PreferenceKey {
    struct Box: Equatable { let proxy: GeometryProxy?; let frame: CGRect
        static func == (a: Box, b: Box) -> Bool { a.frame == b.frame } }
    static var defaultValue = Box(proxy: nil, frame: .zero)
    static func reduce(value: inout Box, nextValue: () -> Box) { value = nextValue() }
}
struct CCVisualEffectModifier<E: CCVisualEffect>: ViewModifier {
    let effect: @Sendable (CCEmptyVisualEffect, GeometryProxy) -> E
    @State private var proxy: GeometryProxy?
    func body(content: Content) -> some View {
        let base = content.background(GeometryReader { p in
            Color.clear.preference(key: CCProxyKey.self, value: .init(proxy: p, frame: p.frame(in: .global)))
        }).onPreferenceChange(CCProxyKey.self) { proxy = $0.proxy }
        if let p = proxy, let e = effect(CCEmptyVisualEffect(), p) as? CCVisualEffectApplying {
            return e.ccApply(AnyView(base))
        }
        return AnyView(base)
    }
}

extension View {
    public func visualEffect(_ effect: @escaping @Sendable (CCEmptyVisualEffect, GeometryProxy) -> some CCVisualEffect) -> some View {
        modifier(CCVisualEffectModifier(effect: effect))
    }
    // No per-item scroll position on iOS 16: items render in their identity phase.
    public func scrollTransition(_ configuration: CCScrollTransitionConfiguration = .interactive, axis: Axis? = nil,
                                 transition: @escaping @Sendable (CCEmptyVisualEffect, CCScrollTransitionPhase) -> some CCVisualEffect) -> some View {
        let e = transition(CCEmptyVisualEffect(), .identity)
        return (e as? CCVisualEffectApplying)?.ccApply(AnyView(self)) ?? AnyView(self)
    }
    public func scrollTransition(topLeading: CCScrollTransitionConfiguration, bottomTrailing: CCScrollTransitionConfiguration, axis: Axis? = nil,
                                 transition: @escaping @Sendable (CCEmptyVisualEffect, CCScrollTransitionPhase) -> some CCVisualEffect) -> some View {
        scrollTransition(.interactive, axis: axis, transition: transition)
    }
}
