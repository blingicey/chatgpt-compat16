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

// A value can be built afresh or copied from an earlier binding. A per-value
// increment loses the second command when both copies start at serial zero.
private enum CCScrollCommand {
    static let lock = NSLock()
    static var counter = 0
    static func issue() -> Int {
        lock.lock()
        defer { lock.unlock() }
        counter &+= 1
        return counter
    }
}

// Keep the registered ID type even when an edge or a gesture clears the
// current ID. Reuse the existing existential slot in ScrollPosition.
private protocol CCPositionKey: Hashable, Sendable {
    var value: (any Hashable & Sendable)? { get }
    var key: AnyHashable? { get }
    func identify(_ child: _VariadicView_Children.Element) -> AnyHashable?
    func reading(_ id: AnyHashable?) -> any CCPositionKey
}
private struct CCTypedKey<ID: Hashable & Sendable>: CCPositionKey {
    let id: ID?
    var value: (any Hashable & Sendable)? { id }
    var key: AnyHashable? { id.map(AnyHashable.init) }
    func identify(_ child: _VariadicView_Children.Element) -> AnyHashable? {
        child.id(as: ID.self).map(AnyHashable.init)
    }
    func reading(_ id: AnyHashable?) -> any CCPositionKey {
        CCTypedKey(id: id?.base as? ID)
    }
}
private func ccRegisteredKey<ID: Hashable & Sendable>(_ type: ID.Type) -> (any CCPositionKey)? {
    if type == Never.self { return nil }
    return CCTypedKey<ID>(id: nil)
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

    public init(id: some Hashable & Sendable, anchor: UnitPoint? = nil) { set(.id(AnyHashable(id), anchor)); rawID = CCTypedKey(id: id) }
    public init(idType: (some Hashable & Sendable).Type = Never.self) { rawID = ccRegisteredKey(idType) }
    public init(idType: (some Hashable & Sendable).Type = Never.self, edge: Edge) { self.init(idType: idType); set(.edge(edge)) }
    public init(idType: (some Hashable & Sendable).Type = Never.self, point: CGPoint) { self.init(idType: idType); set(.point(point)) }
    public init(idType: (some Hashable & Sendable).Type = Never.self, x: CGFloat, y: CGFloat) { self.init(idType: idType); set(.point(CGPoint(x: x, y: y))) }
    public init(idType: (some Hashable & Sendable).Type = Never.self, x: CGFloat) { self.init(idType: idType); set(.x(x)) }
    public init(idType: (some Hashable & Sendable).Type = Never.self, y: CGFloat) { self.init(idType: idType); set(.y(y)) }

    mutating func set(_ t: Target) { target = t; rawID = source?.reading(nil); userPositioned = false; serial = CCScrollCommand.issue() }
    public mutating func scrollTo(id: some Hashable & Sendable, anchor: UnitPoint? = nil) { set(.id(AnyHashable(id), anchor)); rawID = CCTypedKey(id: id) }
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
    fileprivate var source: (any CCPositionKey)? { rawID as? any CCPositionKey }
    public var viewID: (any Hashable & Sendable)? { source?.value }
    public func viewID<T>(type: T.Type) -> T? where T: Hashable, T: Sendable { viewID as? T }
    public static func == (lhs: CCScrollPosition, rhs: CCScrollPosition) -> Bool {
        lhs.target == rhs.target && lhs.userPositioned == rhs.userPositioned && lhs.serial == rhs.serial && lhs.source?.key == rhs.source?.key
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
    var onUpdate: [(UIScrollView) -> Void] = []
    var onDetach: [(UIScrollView) -> Void] = []
    var animated = false
    func refresh(_ configure: (CCScrollHook) -> Void, animated: Bool) {
        self.animated = animated
        onGeometry.removeAll()
        onPhase.removeAll()
        onAttach.removeAll()
        onUserScroll.removeAll()
        onUpdate.removeAll()
        onDetach.removeAll()
        configure(self)
        if let s = scrollView {
            for f in onUpdate { f(s) }
            changed(s)
        }
    }
    private var observations: [NSKeyValueObservation] = []
    var isAttached: Bool { !observations.isEmpty }
    private(set) var phase: CCScrollPhase = .idle
    private var link: CADisplayLink?

    func attach(_ s: UIScrollView) {
        guard s !== scrollView else { return }
        detach()
        scrollView = s
        observations.append(s.observe(\.contentOffset, options: [.new]) { [weak self] v, _ in self?.changed(v) })
        observations.append(s.observe(\.contentSize, options: [.new]) { [weak self] v, _ in self?.changed(v) })
        observations.append(s.observe(\.bounds, options: [.new]) { [weak self] v, _ in self?.changed(v) })
        observations.append(s.observe(\.contentInset) { [weak self] v, _ in self?.changed(v) })
        observations.append(s.observe(\.adjustedContentInset) { [weak self] v, _ in self?.changed(v) })
        s.panGestureRecognizer.addTarget(self, action: #selector(pan(_:)))
        for f in onAttach { f(s) }
        for f in onUpdate { f(s) }
        changed(s)
    }
    func detach() {
        observations.forEach { $0.invalidate() }; observations = []
        scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(pan(_:)))
        link?.invalidate(); link = nil
        setPhase(.idle)
        if let s = scrollView { for f in onDetach { f(s) } }
        scrollView = nil
        phase = .idle
    }
    deinit { observations.forEach { $0.invalidate() }; link?.invalidate() }

    func changed(_ s: UIScrollView) {
        guard s === scrollView else { return }
        for f in onGeometry { f(s) }
    }

    private func setPhase(_ p: CCScrollPhase, velocity: CGVector? = nil) {
        guard p != phase, let s = scrollView else { return }
        let old = phase; phase = p
        let ctx = CCScrollPhaseChangeContext(_geometry: CCScrollGeometry(s), _velocity: velocity)
        for f in onPhase { f(old, p, ctx) }
    }
    #if targetEnvironment(simulator)
    func testBeginDrag() { setPhase(.interacting) }
    #endif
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
            } else { link?.invalidate(); link = nil; setPhase(.idle, velocity: CGVector(dx: -v.x, dy: -v.y)) }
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
    private var retryScheduled = false
    func refreshAttachment() {
        guard let window, hook.scrollView?.window !== window else { return }
        // Preserve the timer back-off while unmatched. An update still
        // gets one search even after the last scheduled retry.
        if hook.isAttached {
            hook.detach()
            tries = 0
        }
        setNeedsLayout()
    }
    override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { hook.detach() }; tries = 0; setNeedsLayout() }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let w = window else { return }
        if let s = hook.scrollView, s.window === w { hook.changed(s); return }      // attached: keep it (frames differ by safe area / keyboard)
        if let s = find(in: w) { tries = 0; hook.attach(s); return }
        guard tries < 20, !retryScheduled else { return }
        tries += 1
        retryScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(tries)) { [weak self] in
            guard let self else { return }
            self.retryScheduled = false
            if let w = self.window, self.hook.scrollView?.window !== w { self.setNeedsLayout() }
        }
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
        return CCScrollProbeView(hook: context.coordinator)
    }
    func updateUIView(_ v: CCScrollProbeView, context: Context) {
        let t = context.transaction
        updateProbe(v, animated: t.animation != nil && !t.disablesAnimations)
    }
    func updateProbe(_ v: CCScrollProbeView, animated: Bool) {
        v.refreshAttachment()
        v.hook.refresh(configure, animated: animated)
    }
    static func dismantleUIView(_ v: CCScrollProbeView, coordinator: CCScrollHook) { coordinator.detach() }
}

// MARK: - modifiers

struct CCScrollGeometryModifier<T: Equatable>: ViewModifier {
    let transform: (CCScrollGeometry) -> T
    let action: (T, T) -> Void
    final class Box { var queued = false; var last: T?; var transform: ((CCScrollGeometry) -> T)?; var action: ((T, T) -> Void)? }
    @State private var box = Box()
    func body(content: Content) -> some View {
        let b = box, transform = transform, action = action
        return content.background(CCScrollProbe { hook in
            // Install the latest callbacks from updateUIView on the UIKit
            // thread. A SwiftUI body evaluation can run on the render thread.
            b.transform = transform
            b.action = action
            hook.onAttach.append { s in b.last = b.transform?(CCScrollGeometry(s)) }
            hook.onGeometry.append { [weak hook] s in
                // KVO can run inside layout. Deliver only a settled value outside the update.
                guard !b.queued else { return }
                b.queued = true
                DispatchQueue.main.async { [weak s] in
                    b.queued = false
                    guard let s, hook?.scrollView === s, let tf = b.transform else { return }
                    let value = tf(CCScrollGeometry(s))
                    let old = b.last
                    b.last = value
                    if let old, old != value { b.action?(old, value) }
                }
            }
        })
    }
}

struct CCScrollPhaseModifier: ViewModifier {
    let action: (CCScrollPhase, CCScrollPhase, CCScrollPhaseChangeContext) -> Void
    final class Box { var action: ((CCScrollPhase, CCScrollPhase, CCScrollPhaseChangeContext) -> Void)? }
    @State private var box = Box()
    func body(content: Content) -> some View {
        let b = box, action = action
        return content.background(CCScrollProbe { hook in
            b.action = action
            hook.onPhase.append { o, n, c in b.action?(o, n, c) }
        })
    }
}

// A visibility notification is not a request to change a position. Sample
// only a moving user gesture, including its deceleration, after UIKit layout.
// No pending sample can cross a detach or a new application command.
private final class CCPositionReader {
    let listener = CCTargetListener()
    private var generation = 0
    private var last: CGPoint?
    private var queued = false
    private var finishing = false

    func cancel(endingGesture: Bool = false) {
        if !endingGesture { listener.landing = nil }
        generation &+= 1
        last = nil
        queued = false
        finishing = false
    }

    func install(_ hook: CCScrollHook, anchor: UnitPoint?, begin: @escaping () -> Void,
                 report: @escaping (AnyHashable) -> Void) {
        hook.onUserScroll.append { [weak hook] in
            guard let s = hook?.scrollView else { return }
            self.cancel()
            self.last = s.contentOffset
            begin()
        }
        hook.onDetach.append { _ in self.cancel() }
        let sample: (UIScrollView) -> Void = { [weak hook] s in
            guard !self.queued else { return }
            // After idle accept just the endpoint of this gesture's own
            // viewAligned animation. Ignore all intermediate KVO frames.
            let arrival = self.last == nil ? self.listener.landing : nil
            if let arrival {
                guard arrival.owner === s, arrival.target == s.contentOffset else { return }
                self.listener.landing = nil
            }
            guard let old = self.last ?? arrival?.start,
                  self.finishing || old != s.contentOffset else { return }
            self.queued = true
            let token = self.generation
            DispatchQueue.main.async { [weak s, weak hook] in
                guard token == self.generation else { return }
                self.queued = false
                guard let s, hook?.scrollView === s, s.window != nil else { self.cancel(); return }
                if let arrival {
                    guard arrival.target == s.contentOffset, !s.isTracking, !s.isDragging, !s.isDecelerating else { return }
                } else {
                    self.last = s.contentOffset
                    if self.finishing { self.cancel(endingGesture: true) }
                }
                guard old != s.contentOffset else { return }
                if let key = self.listener.key(in: s, at: anchor) {
                    report(key)
                } else {
                    // A jump can precede realization of the lazy rows. Sample
                    // once more after layout only for this exact movement.
                    let offset = s.contentOffset, revision = self.generation
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak s, weak hook] in
                        guard revision == self.generation, let s, s.window != nil,
                              hook?.scrollView === s, s.contentOffset == offset,
                              let key = self.listener.key(in: s, at: anchor) else { return }
                        report(key)
                    }
                }
            }
        }
        hook.onGeometry.append(sample)
        hook.onPhase.append { [weak hook] _, next, _ in
            guard next == .idle, self.last != nil, let s = hook?.scrollView else { return }
            self.finishing = true
            let landing = CCRowLanding(s)
            self.listener.landing = landing
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self, weak landing] in
                if self?.listener.landing === landing { self?.listener.landing = nil }
            }
            sample(s)
        }
    }
}

struct CCScrollPositionModifier: ViewModifier {
    @Binding var position: CCScrollPosition
    let anchor: UnitPoint?
    final class Box {
        weak var owner: UIScrollView?
        var applied: Int?
        var pending: Int?
        fileprivate let reader = CCPositionReader()
        var edgeLayout: CCScrollGeometry?
        var userSerial: Int?
        // An animated request starts with the pre-scroll geometry. Only
        // release an established hold on an independent move. A resize
        // can leave even an in-flight scroll landing on the old edge.
        func correct(_ s: UIScrollView, edge: Edge) -> Bool {
            guard let old = edgeLayout else { return false }
            let g = CCScrollGeometry(s)
            let vertical = edge == .top || edge == .bottom
            func endpoint(_ layout: CCScrollGeometry) -> CGFloat {
                let i = layout.contentInsets
                switch edge {
                case .top: return -i.top
                case .bottom: return max(-i.top, layout.contentSize.height + i.bottom - layout.containerSize.height)
                case .leading: return -i.leading
                case .trailing: return max(-i.leading, layout.contentSize.width + i.trailing - layout.containerSize.width)
                }
            }
            let offset = vertical ? g.contentOffset.y : g.contentOffset.x
            if abs(offset - endpoint(g)) <= 2 {
                edgeLayout = g
                return false
            }
            if abs(offset - endpoint(old)) > 2 {
                let was = vertical ? old.contentOffset.y : old.contentOffset.x
                guard abs(was - endpoint(old)) <= 2 else { return false }
                edgeLayout = nil
                return false
            }
            return true
        }
    }
    @State private var box = Box()
    func body(content: Content) -> some View {
        let b = box, request = position, binding = $position, fallback = anchor
        return ScrollViewReader { proxy in
            content.background(CCScrollProbe { hook in
                hook.onAttach.append { s in
                    guard b.owner !== s else { return }
                    b.owner = s
                    b.applied = nil
                    b.pending = nil
                    b.edgeLayout = nil
                }
                hook.onDetach.append { _ in b.pending = nil }
                b.reader.install(hook, anchor: fallback, begin: {
                    b.pending = nil; b.edgeLayout = nil
                    var p = binding.wrappedValue
                    b.applied = p.serial
                    b.userSerial = p.serial
                    if !p.userPositioned {
                        p.userPositioned = true
                        p.target = .none
                        p.rawID = p.source?.reading(nil)
                        binding.wrappedValue = p
                    }
                }, report: { key in
                    var current = binding.wrappedValue
                    guard current.userPositioned, current.serial == b.userSerial,
                          case .none = current.target, let source = current.source,
                          source.key != key else { return }
                    current.rawID = source.reading(key)
                    binding.wrappedValue = current
                })
                let apply: (UIScrollView) -> Void = { [weak hook] s in
                    guard let hook else { return }
                    if case .none = request.target { b.pending = nil; b.applied = nil; return }
                    let repeatEdge = b.applied == request.serial
                    if repeatEdge {
                        guard case .edge = request.target, let old = b.edgeLayout,
                              CCScrollGeometry(s) != old else { return }
                    }
                    guard !request.userPositioned, b.pending != request.serial,
                          s.bounds.width > 0, s.bounds.height > 0, s.contentSize != .zero else { return }
                    let animate = hook.animated && !repeatEdge
                    b.pending = request.serial
                    DispatchQueue.main.async { [weak s, weak hook] in
                        // A replacement can be processing the same serial.
                        guard let s, b.owner === s, b.pending == request.serial else { return }
                        guard let hook, hook.scrollView === s else { b.pending = nil; return }
                        s.layoutIfNeeded()
                        guard b.owner === s, b.pending == request.serial else { return }
                        b.pending = nil
                        guard !s.isTracking, !s.isDragging, binding.wrappedValue == request else { return }
                        if repeatEdge {
                            guard case let .edge(edge) = request.target, b.correct(s, edge: edge) else { return }
                        }
                        b.applied = request.serial
                        if case .edge = request.target { b.edgeLayout = CCScrollGeometry(s) }
                        else { b.edgeLayout = nil }
                        if case let .id(id, a) = request.target {
                            func move<ID: Hashable>(_ key: ID) {
                                if animate { withAnimation { proxy.scrollTo(key, anchor: a ?? fallback) } }
                                else { proxy.scrollTo(key, anchor: a ?? fallback) }
                            }
                            if let key = request.viewID { move(key) } else { move(id) }
                            b.reader.listener.afterProxyScroll()
                        } else {
                            hook.scroll(to: request.target, animated: animate)
                        }
                    }
                }
                hook.onUpdate.append(apply)
                hook.onGeometry.append(apply)
            }).transformEnvironment(\.ccTargetListeners) { list in
                guard let source = request.source else { return }
                list.append(CCTargetConfiguration(listener: b.reader.listener, threshold: 0,
                    identify: { source.identify($0) }))
            }
        }
    }
}

struct CCScrollIDModifier<ID: Hashable>: ViewModifier {
    @Binding var id: ID?
    let anchor: UnitPoint?
    final class Box {
        fileprivate let reader = CCPositionReader()
        weak var owner: UIScrollView?
        var hadOwner = false
        var appeared = false
        var reported: ID?
        var expected: ID?
        var command = 0
        var width: CGFloat = 0
    }
    @State private var box = Box()
    func body(content: Content) -> some View {
        let b = box, binding = $id
        return ScrollViewReader { proxy in
            let issue: (ID?) -> Void = { value in
                b.reader.cancel()
                b.command &+= 1
                guard let value else { return }
                let token = b.command
                DispatchQueue.main.async {
                    guard token == b.command, binding.wrappedValue == value else { return }
                    proxy.scrollTo(value, anchor: anchor)
                    b.reader.listener.afterProxyScroll()
                }
            }
            content.onAppear {
                guard !b.appeared else { return }
                b.appeared = true
                issue(id)
            }.onDisappear {
                b.command &+= 1
                b.reader.cancel()
            }.onChange(of: id) { new in
                let echo = b.reported
                b.reported = nil
                if new == nil || new != echo { issue(new) }
            }.background(CCScrollProbe { hook in
                hook.onAttach.append { s in
                    guard b.owner !== s else { return }
                    b.owner = s
                    // onAppear handles the first view, even if it attaches late.
                    if b.hadOwner { issue(binding.wrappedValue) }
                    b.hadOwner = true
                    b.width = 0
                }
                // iOS 18 keeps the bound page when a pager gets another width, as when the phone is turned (measured:
                // native/PagerRotate.swift). Without a bound page or scrollTargetLayout the offset stays as it is.
                hook.onGeometry.append { s in
                    let old = b.width, width = s.bounds.width
                    guard width > 0, width != old else { return }
                    b.width = width
                    let page = old > 0 ? (s.contentOffset.x / old).rounded() : 0
                    guard page > 0, abs(s.contentOffset.x - page * old) < 1, binding.wrappedValue != nil, s.isPagingEnabled,
                          !s.isTracking, !s.isDragging, !s.isDecelerating, b.reader.listener.probes.count > 0 else { return }
                    s.contentOffset.x = page * width        // before the row is laid out anew (CCScrollTargets) around it
                }
                b.reader.install(hook, anchor: anchor, begin: {
                    b.command &+= 1
                    b.expected = binding.wrappedValue
                }, report: { key in
                    guard let value = key.base as? ID, binding.wrappedValue == b.expected,
                          value != b.expected else { return }
                    b.expected = value
                    b.reported = value
                    binding.wrappedValue = value
                })
            }).transformEnvironment(\.ccTargetListeners) { list in
                list.append(CCTargetConfiguration(listener: b.reader.listener, threshold: 0,
                    identify: { $0.id(as: ID.self).map(AnyHashable.init) }))
            }
        }
    }
}

struct CCHookModifier: ViewModifier {
    let configure: (CCScrollHook) -> Void
    func body(content: Content) -> some View { content.background(CCScrollProbe(configure: configure)) }
}

// Remember the offset relative to the *old* scrollable extent. An offset-only
// notification also matters (accessibility, proxy, deceleration or a manual jump).
private final class CCAnchorState {
    private weak var owner: UIScrollView?
    private var previous: CCScrollGeometry?
    private var previousAnchor: UnitPoint?
    private var returning = false
    private var touchCheck: DispatchWorkItem?
    func attach(_ s: UIScrollView) {
        returning = owner === s && previous != nil
        if !returning {
            owner = s; previous = nil; pinnedX = false; pinnedY = false
        }
    }
    func detach(_ s: UIScrollView) {
        scheduled = nil
        touchCheck?.cancel()
        touchCheck = nil
        // An offset change can still be queued when the list leaves.
        pinnedX = pinnedX && previous?.contentOffset.x == s.contentOffset.x
        pinnedY = pinnedY && previous?.contentOffset.y == s.contentOffset.y
    }
    var pinnedX = false
    var pinnedY = false
    var adjusting = false
    weak var scheduled: UIScrollView?
    func schedule(_ s: UIScrollView, _ a: UnitPoint?, _ roles: Set<Int>) {
        guard !adjusting, scheduled !== s else { return }
        scheduled = s
        // During a safe-area change SwiftUI can restore the pre-layout
        // offset after sending bounds/inset KVO. Compare consecutive
        // settled geometries, not transient notifications in between.
        DispatchQueue.main.async { [weak self, weak s] in
            guard let self, let s, self.scheduled === s else { return }
            self.scheduled = nil
            self.update(s, a, roles)
        }
    }
    func update(_ s: UIScrollView, _ a: UnitPoint?, _ roles: Set<Int>) {
        let deferred = touchCheck != nil
        touchCheck?.cancel()
        touchCheck = nil
        guard let a else { previous = nil; pinnedX = false; pinnedY = false; return }
        guard !adjusting, s.bounds.width > 0, s.bounds.height > 0,
              s.contentSize != .zero else { return }
        let g = CCScrollGeometry(s), old = previous
        let resumed = returning
        returning = false
        guard g != old else { return }
        let i = s.adjustedContentInset
        let target = CGPoint(
            x: -i.left + max(0, s.contentSize.width + i.left + i.right - s.bounds.width) * a.x,
            y: -i.top + max(0, s.contentSize.height + i.top + i.bottom - s.bounds.height) * a.y)
        let resized = old?.contentSize != g.contentSize || old?.containerSize != g.containerSize
            || old?.contentInsets != g.contentInsets
        var p = s.contentOffset
        if resumed || deferred {
            // Correct only a previously held edge. Never replay the initial
            // position over a move made while detached or before touch-up.
            pinnedX = pinnedX && previousAnchor == a && (a.x == 0 || a.x == 1) && old?.contentOffset.x == p.x
            pinnedY = pinnedY && previousAnchor == a && (a.y == 0 || a.y == 1) && old?.contentOffset.y == p.y
        }
        if s.isTracking, !s.isDragging, !s.isDecelerating, a == .bottom,
           roles.contains(1), pinnedY, previousAnchor == a, let old,
           old.contentOffset == p, g.contentSize.height > old.contentSize.height, target.y > p.y + 2 {
            // Keep the last settled geometry. A stationary touch can end
            // without a pan callback or a further geometry notification.
            let check = DispatchWorkItem { [weak self, weak s] in
                guard let self, let s, s.window != nil else { return }
                self.schedule(s, a, roles)
            }
            touchCheck = check
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: check)
            return
        }
        if resized && !s.isTracking && !s.isDragging && !s.isDecelerating {
            let initial = old == nil && roles.contains(0)
            if initial || (roles.contains(1) && pinnedX) { p.x = target.x }
            if initial || (roles.contains(1) && pinnedY) { p.y = target.y }
            if abs(p.x - s.contentOffset.x) > 0.5 || abs(p.y - s.contentOffset.y) > 0.5 {
                adjusting = true
                s.setContentOffset(p, animated: false)
                adjusting = false
            }
        }
        previous = CCScrollGeometry(s)
        previousAnchor = a
        pinnedX = abs(s.contentOffset.x - target.x) <= 2
        pinnedY = abs(s.contentOffset.y - target.y) <= 2
    }
}

// A row belongs to the enclosing scroll view, unlike a modifier around the scroll
// view itself. Measure after layout, against the viewport in content coordinates.
// Lazy rows that are evicted send their last falling edge on detach.
private final class CCVisibilityView: UIView {
    private weak var owner: UIScrollView?
    private var watches: [NSKeyValueObservation] = []
    private var queued = false
    private var visible: Bool?
    private var viewport: (CGPoint, CGRect, CGSize)?
    var threshold: CGFloat = 0.5
    var action: ((Bool) -> Void)?
    var measured: ((UIScrollView?, CGRect, CGFloat) -> Void)?
    var targetRows: [CCTargetRow] = []

    override func didMoveToWindow() { super.didMoveToWindow(); schedule() }
    override func layoutSubviews() { super.layoutSubviews(); schedule() }
    func schedule(geometryOnly: Bool = false) {
        // Layout, a new row/listener, a changed threshold or a proxy jump
        // can invalidate a pending KVO sample even at the same offset.
        if !geometryOnly { viewport = nil }
        guard !queued else { return }
        queued = true
        DispatchQueue.main.async { [weak self] in self?.measure() }
    }
    private func measure() {
        queued = false
        var parent = superview
        while let view = parent, !(view is UIScrollView) { parent = view.superview }
        // Position readers inspect live frames on demand. Only visibility
        // callbacks and viewAligned need a continuous geometry subscription.
        let wanted = action != nil || targetRows.contains { $0.measure != nil || $0.listener.delivers }
        let s = window == nil || !wanted ? nil : parent as? UIScrollView
        if owner !== s {
            viewport = nil
            watches.removeAll()
            owner = s
            if let s {
                watches = [
                    s.observe(\.bounds) { [weak self] _, _ in self?.schedule(geometryOnly: true) },
                    s.observe(\.contentOffset) { [weak self] _, _ in self?.schedule(geometryOnly: true) },
                    s.observe(\.contentSize) { [weak self] _, _ in self?.schedule(geometryOnly: true) }
                ]
            }
        }
        var rect = CGRect.zero, fraction: CGFloat = 0
        if let s, bounds.width > 0, bounds.height > 0 {
            let current = (s.contentOffset, s.bounds, s.contentSize)
            if let viewport, viewport == current { return }
            viewport = current
            #if targetEnvironment(simulator)
            ccCountScrollMeasurement(s)
            #endif
            rect = convert(bounds, to: s)
            let part = rect.intersection(s.bounds)
            if !part.isNull, rect.width > 0, rect.height > 0 {
                fraction = part.width * part.height / (rect.width * rect.height)
            }
        }
        let next = fraction > 0 && fraction >= threshold
        if next != visible { visible = next; action?(next) }
        measured?(s, rect, fraction)
    }
    func stop() {
        watches.removeAll()
        if visible == true, let f = action { DispatchQueue.main.async { f(false) } }
        measured?(nil, .zero, 0)
        measured = nil; targetRows.removeAll()
        action = nil
        owner = nil
    }
}
private struct CCVisibilityProbe: UIViewRepresentable {
    let threshold: Double
    let action: (Bool) -> Void
    func makeUIView(context: Context) -> CCVisibilityView {
        let v = CCVisibilityView()
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ view: CCVisibilityView, context: Context) {
        view.threshold = CGFloat(min(1, max(0, threshold)))
        view.action = action
        view.schedule()
    }
    static func dismantleUIView(_ view: CCVisibilityView, coordinator: ()) { view.stop() }
}
extension View {
    func ccWatchVisibility(_ threshold: Double, _ action: @escaping (Bool) -> Void) -> some View {
        background(CCVisibilityProbe(threshold: threshold, action: action))
    }
}

// Visibility callbacks and both position bindings coexist. They share one
// geometry probe per row but have independent thresholds and registered IDs.
private struct CCTargetConfiguration {
    let listener: CCTargetListener
    let threshold: Double
    let identify: (_VariadicView_Children.Element) -> AnyHashable?
    var measure: ((ObjectIdentifier, UIScrollView?, CGRect) -> Void)? = nil
}
// Shared only by row probes that carry both the reader and the aligner.
// A command, another gesture or a detach cancels the pending correction.
private final class CCRowLanding {
    weak var owner: UIScrollView?
    let start: CGPoint
    var target: CGPoint?
    init(_ s: UIScrollView) { owner = s; start = s.contentOffset }
}

private final class CCTargetListener {
    var landing: CCRowLanding?
    // A reader jump may apply its final offset during layout without sending
    // another KVO event afterwards. Recheck the realised probes once; never
    // guess the visible IDs from the requested destination.
    let probes = NSHashTable<CCVisibilityView>.weakObjects()
    // Read live frames, not the order or visibility set from a previous
    // layout. A row wholly beneath a bar cannot own the viewport anchor.
    @MainActor func key(in s: UIScrollView, at anchor: UnitPoint?) -> AnyHashable? {
        let box = s.bounds.inset(by: s.adjustedContentInset)
        guard box.width > 0, box.height > 0 else { return nil }
        let horizontal = s.contentSize.width > box.width + 1 && s.contentSize.height <= box.height + 1
        let a = horizontal ? anchor?.x : anchor?.y
        let length = horizontal ? box.width : box.height
        let start = horizontal ? box.minX : box.minY
        let p = start + min(length - 0.01, max(0.01, length * (a ?? 0)))
        var best: (CGFloat, CGFloat, AnyHashable)?
        for probe in probes.allObjects where probe.window != nil {
            guard let row = probe.targetRows.first(where: { $0.listener === self }) else { continue }
            var parent = probe.superview
            while let v = parent, !(v is UIScrollView) { parent = v.superview }
            guard parent === s else { continue }
            let visible = probe.convert(probe.bounds, to: s).intersection(box)
            guard !visible.isEmpty else { continue }
            let lo = horizontal ? visible.minX : visible.minY
            let hi = horizontal ? visible.maxX : visible.maxY
            let distance = max(0, max(lo - p, p - hi))
            if best == nil || distance < best!.0 || (distance == best!.0 && lo > best!.1) {
                best = (distance, lo, row.key)
            }
        }
        return best?.2
    }
    func afterProxyScroll() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.probes.allObjects.forEach { $0.schedule() }
        }
    }
    // Variadic children can carry environment values captured before
    // re-rooting. Only the nearest UIKit scroll view can own a measurement.
    // Merge actual visible frames from all stacks in that scroll view.
    private weak var owner: UIScrollView?
    private var deliver: (([AnyHashable]) -> Void)?
    var delivers: Bool { deliver != nil }
    private var visible: [ObjectIdentifier: (AnyHashable, CGRect)] = [:]
    private var last: [AnyHashable]?
    private var queued = false
    func attach(_ s: UIScrollView, deliver: @escaping ([AnyHashable]) -> Void) {
        self.deliver = deliver
        guard owner !== s else { return }
        owner = s
        visible.removeAll()
        last = nil
        probes.allObjects.forEach { $0.schedule() }
    }
    func detach() {
        deliver = nil
        owner = nil
        visible.removeAll()
    }
    func visibility(_ token: ObjectIdentifier, _ key: AnyHashable, _ view: UIScrollView?, _ frame: CGRect) {
        guard deliver != nil else { return }
        if let view, view === owner, !frame.isEmpty {
            if let old = visible[token], old.0 == key, old.1 == frame { return }
            visible[token] = (key, frame)
        } else if visible.removeValue(forKey: token) == nil { return }
        guard !queued else { return }
        queued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            queued = false
            guard let s = owner, let deliver else { return }
            let horizontal = s.contentSize.width > s.bounds.width && s.contentSize.height <= s.bounds.height
            let rtl = s.effectiveUserInterfaceLayoutDirection == .rightToLeft
            let ordered = visible.values.sorted { a, b in
                let x = rtl ? a.1.maxX > b.1.maxX : a.1.minX < b.1.minX
                if horizontal { return x }
                return a.1.minY == b.1.minY ? x : a.1.minY < b.1.minY
            }
            var unique: Set<AnyHashable> = []
            let ids = ordered.compactMap { unique.insert($0.0).inserted ? $0.0 : nil }
            if ids != last { last = ids; deliver(ids) }
        }
    }
}
private struct CCTargetKey: EnvironmentKey {
    static var defaultValue: [CCTargetConfiguration] { [] }
}
private extension EnvironmentValues {
    var ccTargetListeners: [CCTargetConfiguration] {
        get { self[CCTargetKey.self] }
        set { self[CCTargetKey.self] = newValue }
    }
}
private struct CCTargetRow {
    let listener: CCTargetListener
    let key: AnyHashable
    let threshold: CGFloat
    let measure: ((ObjectIdentifier, UIScrollView?, CGRect) -> Void)?
}
private struct CCTargetProbe: UIViewRepresentable {
    let rows: [CCTargetRow]
    func makeUIView(context: Context) -> CCVisibilityView {
        let v = CCVisibilityView()
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ view: CCVisibilityView, context: Context) {
        let token = ObjectIdentifier(view)
        for old in view.targetRows where !rows.contains(where: { $0.listener === old.listener && $0.key == old.key }) {
            old.listener.probes.remove(view)
            old.listener.visibility(token, old.key, nil, .zero)
            old.measure?(token, nil, .zero)
        }
        view.targetRows = rows
        for row in rows { row.listener.probes.add(view) }
        view.measured = { owner, frame, fraction in
            for row in rows {
                row.measure?(token, owner, frame)
                row.listener.visibility(token, row.key, fraction > 0 && fraction >= row.threshold ? owner : nil, frame)
            }
        }
        view.schedule()
    }
    static func dismantleUIView(_ view: CCVisibilityView, coordinator: ()) { view.stop() }
}

#if targetEnvironment(simulator)
// The synthetic row-identity fixture owns the entire supplied scroll view.
@MainActor func ccRowIdentityProbe(_ root: UIScrollView) -> String {
    var probes = 0, typed = 0
    var y: CGFloat = -1
    func walk(_ v: UIView) {
        if let p = v as? CCVisibilityView {
            probes += 1
            if !p.targetRows.isEmpty { typed += 1 }
            if p.targetRows.contains(where: { $0.key == AnyHashable(9) }) {
                y = p.convert(p.bounds, to: root).minY
            }
        }
        v.subviews.forEach { walk($0) }
    }
    walk(root)
    return "probes=\(probes) typed=\(typed) targetY=\(y)"
}
#endif

private struct CCTargetRows: _VariadicView_MultiViewRoot {
    let listeners: [CCTargetConfiguration]
    func body(children: _VariadicView.Children) -> some View {
        return ForEach(children) { child in
            let rows = listeners.compactMap { c -> CCTargetRow? in
                guard let key = c.identify(child) else { return nil }
                return CCTargetRow(listener: c.listener, key: key, threshold: CGFloat(min(1, max(0, c.threshold))), measure: c.measure)
            }
            // Keep the row's type and identity stable across listener changes.
            // An inner scroll's own modifiers install their own listeners.
            ccTargetRow(child, rows: rows)
        }
    }
}

// SwiftUI may evaluate row builders off the main thread. Only reflect
// the type on its first occurrence, and never include a row value.
private enum CCScrollRowDiagnostics {
    static let lock = NSLock()
    static var seen = Set<ObjectIdentifier>()

    static func inspect(_ type: Any.Type, missing: Bool) {
        lock.lock()
        let first = seen.insert(ObjectIdentifier(type)).inserted
        lock.unlock()
        guard first else { return }
        let name = String(reflecting: type)
        guard missing || name.hasPrefix("SwiftUI") else { return }
        "scroll row has no app id (\(name)), jump by id unavailable".withCString { ccCompatLog($0) }
    }
}

// ForEach(children) erases the concrete ID type used by ScrollViewReader.
// Re-apply the child's own ID, even if no current listener accepts that type.
@MainActor private func ccTargetRow(_ child: _VariadicView_Children.Element, rows: [CCTargetRow]) -> AnyView {
    let view = child.environment(\.ccTargetListeners, []).background(CCTargetProbe(rows: rows))
    func identified<ID: Hashable>(_ id: ID) -> AnyView { AnyView(view.id(id)) }
    let appID = child.id(as: AnyHashable.self)
    let key = appID ?? child.id
    CCScrollRowDiagnostics.inspect(type(of: key.base), missing: appID == nil)
    if let id = key.base as? any Hashable { return identified(id) }
    return AnyView(view)
}

// A stack used as the root of another variadic tree is a *single* child.
// Put the row transform inside its original layout tree. Reuse the exact
// root value, including alignment, spacing and pinned views, without reading
// raw offsets. Keep unknown stacks and SDK layouts intact.
// iOS 16 can erase the identifier when flattening a conditional ForEach
// through a variadic tree. Reuse its actual ID key path, never a position
// or a guess based on the element type. Keep the original stack layout.
private protocol CCConditionalChild {}
extension _ConditionalContent: CCConditionalChild {}
private protocol CCConditionalList {
    @MainActor func observedRows<Layout: _VariadicView_ViewRoot>(
        _ layout: Layout, _ rows: CCTargetRows
    ) -> AnyView?
}
extension ForEach: CCConditionalList where Content: View {
    @MainActor fileprivate func observedRows<Layout: _VariadicView_ViewRoot>(
        _ layout: Layout, _ rows: CCTargetRows
    ) -> AnyView? {
        guard Content.self is any CCConditionalChild.Type else { return nil }
        typealias Path = KeyPath<Data.Element, ID>
        var identity: Path?
        for field in Mirror(reflecting: self).children {
            if let id = field.value as? Path { identity = id; break }
            let value = Mirror(reflecting: field.value)
            guard value.displayStyle == .enum else { continue }
            if let path = value.children.first(where: {
                $0.label == "keyPath" && $0.value is Path
            })?.value as? Path { identity = path; break }
        }
        guard let identity else { return nil }
        let make = content
        return AnyView(_VariadicView.Tree(layout) {
            SwiftUI.ForEach(data, id: identity) { value in
                let id = value[keyPath: identity]
                let targets = rows.listeners.map {
                    CCTargetRow(listener: $0.listener, key: AnyHashable(id),
                                threshold: CGFloat(min(1, max(0, $0.threshold))), measure: $0.measure)
                }
                make(value).id(id).environment(\.ccTargetListeners, [])
                    .background(CCTargetProbe(rows: targets))
            }
        })
    }
}

private protocol CCTargetSection {}
extension CCSection: CCTargetSection {}
private protocol CCTargetStack {}
extension VStack: CCTargetStack {}
extension HStack: CCTargetStack {}
extension LazyVStack: CCTargetStack {}
extension LazyHStack: CCTargetStack {}
private protocol CCTargetTree {
    @MainActor func ccInsert(_ rows: CCTargetRows) -> AnyView?
}
extension _VariadicView.Tree: CCTargetTree where Root: _VariadicView_ViewRoot, Content: View {
    @MainActor fileprivate func ccInsert(_ rows: CCTargetRows) -> AnyView? {
        let fields = Mirror(reflecting: self).children
        guard let layout = fields.first(where: { $0.label == "root" })?.value as? Root,
              let base = fields.first(where: { $0.label == "content" })?.value as? Content else { return nil }
        // Flattening a Section into rows loses its grouping and pinning.
        // Keep the native section intact, including its header and footer.
        if base is any CCTargetSection || Mirror(reflecting: layout).children.contains(where: {
            if let pinned = $0.value as? PinnedScrollableViews { return !pinned.isEmpty }
            return false
        }) { return AnyView(self) }
        if let list = base as? any CCConditionalList, let tagged = list.observedRows(layout, rows) {
            return tagged
        }
        return AnyView(_VariadicView.Tree(layout) { _VariadicView.Tree(rows) { base } })
    }
}
private enum CCTargetFallback {
    static let warn: Void = ccCompatLog("scroll stack layout unavailable, using original container")
}
struct CCScrollTargets<Base: View>: View {
    let base: Base
    let enabled: Bool
    @Environment(\.ccTargetListeners) private var listeners
    @Environment(\.ccPageTurn) private var turn
    @MainActor private func rewrapped(_ rows: CCTargetRows) -> AnyView? {
        guard base is any CCTargetStack else { return nil }
        for field in Mirror(reflecting: base).children {
            if let tree = field.value as? any CCTargetTree, let rebuilt = tree.ccInsert(rows) {
                return rebuilt
            }
        }
        _ = CCTargetFallback.warn
        return nil
    }
    var body: some View {
        if enabled, !listeners.isEmpty {
            let rows = CCTargetRows(listeners: listeners)
            if let stack = rewrapped(rows) { stack.id(turn) }
            else { _VariadicView.Tree(rows) { base } }
        } else { base }
    }
}
private struct CCTargetVisibility<ID: Hashable>: ViewModifier {
    let threshold: Double
    let action: ([ID]) -> Void
    @State private var listener = CCTargetListener()
    func body(content: Content) -> some View {
        let report = action, state = listener
        let target = CCTargetConfiguration(listener: state, threshold: threshold,
            identify: { child in child.id(as: ID.self).map { AnyHashable($0) } })
        return content.transformEnvironment(\.ccTargetListeners) { $0.append(target) }
            .background(CCScrollProbe { hook in
                hook.onUpdate.append { s in
                    state.attach(s) { keys in report(keys.compactMap { $0.base as? ID }) }
                }
                hook.onDetach.append { _ in state.detach() }
            })
    }
}

// iOS 16's SwiftUI scroll view owns its delegate. Don't interpose on it.
// Refine the settled UIKit offset once per gesture, after deceleration.
// This preserves the delegate's original drag, zoom and keyboard handling.
private final class CCTargetMotion {
    private var rows: [ObjectIdentifier: CGRect] = [:]
    private weak var owner: UIScrollView?
    private var start: CCScrollGeometry?
    private var velocity = CGVector.zero
    private var generation = 0
    private var originalPaging: Bool?
    let listener = CCTargetListener()
    func attach(_ s: UIScrollView, paging: Bool) {
        if owner !== s { rows.removeAll(); owner = s }
        if paging {
            if originalPaging == nil { originalPaging = s.isPagingEnabled }
            if !s.isPagingEnabled { s.isPagingEnabled = true }
        } else if let originalPaging {
            s.isPagingEnabled = originalPaging
            self.originalPaging = nil
        }
    }
    func detach(_ s: UIScrollView) {
        generation &+= 1
        start = nil
        if let originalPaging { s.isPagingEnabled = originalPaging }
        originalPaging = nil
        owner = nil
        rows.removeAll()
    }
    func measure(_ key: ObjectIdentifier, _ view: UIScrollView?, _ frame: CGRect) {
        if let view, owner == nil { owner = view }
        if let view, view === owner, !frame.isEmpty { rows[key] = frame }
        else { rows[key] = nil }
    }
    func phase<B: CCScrollTargetBehavior>(_ phase: CCScrollPhase, _ context: CCScrollPhaseChangeContext,
                                          _ behavior: B, _ environment: EnvironmentValues) {
        if phase == .interacting {
            generation &+= 1
            start = context.geometry
            velocity = .zero
            return
        }
        if let v = context.velocity { velocity = v }
        guard phase == .idle, let first = start else { return }
        start = nil
        let token = generation
        let settled = context.geometry.contentOffset
        guard settled != first.contentOffset else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, token == generation, let s = owner, s.contentOffset == settled, !s.isDecelerating,
                  !s.isTracking, !s.isDragging, s.window != nil else { return }
            var axes: Axis.Set = []
            let i = s.adjustedContentInset
            if s.contentSize.width + i.left + i.right > s.bounds.width { axes.insert(.horizontal) }
            if s.contentSize.height + i.top + i.bottom > s.bounds.height { axes.insert(.vertical) }
            guard !axes.isEmpty else { return }
            var point = s.contentOffset
            if let aligned = behavior as? CCViewAlignedScrollTargetBehavior {
                // Only realised rows have geometry. Choose the nearest row
                // on each scrolling axis, using its actual spacing and inset.
                // A modified stack or unknown container may be exposed as
                // a single child. Its origin is not an alignment target.
                guard self.rows.count >= 2 else { return }
                let kind = aligned.limitBehavior.kind
                func nearest(_ axis: Axis, _ old: CGFloat, _ end: CGFloat) -> CGFloat {
                    let x = axis == .horizontal
                    let start = x ? -i.left : -i.top
                    let length = x ? s.bounds.width - i.left - i.right : s.bounds.height - i.top - i.bottom
                    let maximum = start + (x ? s.contentSize.width : s.contentSize.height) - length
                    guard length > 0, maximum > start, end > start + 0.5, end < maximum - 0.5 else { return end }
                    var targets: Set<CGFloat> = [start, maximum]
                    for row in self.rows.values {
                        let origin = (x ? row.minX : row.minY) + start
                        let span = x ? row.width : row.height
                        // There is no better origin while reading the middle
                        // of a card that spans the entire viewport.
                        if span > length, end >= origin, end + length <= origin + span { return end }
                        if origin > start && origin < maximum { targets.insert(origin) }
                    }
                    let offsets = targets.sorted()
                    guard let index = offsets.indices.min(by: { abs(offsets[$0] - end) < abs(offsets[$1] - end) })
                        else { return end }
                    if (1...3).contains(kind),
                       let origin = offsets.indices.min(by: { abs(offsets[$0] - old) < abs(offsets[$1] - old) }) {
                        let limit = kind == 3 ? 1 : 3
                        return offsets[max(origin - limit, min(origin + limit, index))]
                    }
                    return offsets[index]
                }
                if axes.contains(.horizontal) { point.x = nearest(.horizontal, first.contentOffset.x, point.x) }
                if axes.contains(.vertical) { point.y = nearest(.vertical, first.contentOffset.y, point.y) }
            } else {
                let original = CCScrollTarget(rect: first.visibleRect, anchor: nil)
                var proposal = CCScrollTarget(rect: s.bounds, anchor: nil)
                let context = CCScrollTargetBehaviorContext(_original: original, _velocity: self.velocity,
                    _contentSize: s.contentSize, _containerSize: s.bounds.size, _axes: axes, _env: environment)
                behavior.updateTarget(&proposal, context: context)
                let a = proposal.anchor ?? .topLeading
                if axes.contains(.horizontal) {
                    point.x = proposal.rect.minX + (proposal.rect.width - s.bounds.width) * a.x
                }
                if axes.contains(.vertical) {
                    point.y = proposal.rect.minY + (proposal.rect.height - s.bounds.height) * a.y
                }
            }
            guard point.x.isFinite, point.y.isFinite, token == generation, s.contentOffset == settled else { return }
            point.x = max(-i.left, min(point.x, s.contentSize.width + i.right - s.bounds.width))
            point.y = max(-i.top, min(point.y, s.contentSize.height + i.bottom - s.bounds.height))
            if abs(point.x - s.contentOffset.x) > 0.5 || abs(point.y - s.contentOffset.y) > 0.5 {
                if behavior is CCViewAlignedScrollTargetBehavior {
                    for probe in self.listener.probes.allObjects {
                        for row in probe.targetRows {
                            if let landing = row.listener.landing, landing.owner === s, landing.start == settled {
                                landing.target = point
                            }
                        }
                    }
                }
                s.setContentOffset(point, animated: true)
            }
        }
    }
}
private struct CCTargetBehaviorModifier<B: CCScrollTargetBehavior>: ViewModifier {
    let behavior: B
    @State private var motion = CCTargetMotion()
    @Environment(\.self) private var environment
    func body(content: Content) -> some View {
        let state = motion, env = environment, value = behavior
        let paging = value is CCPagingScrollTargetBehavior
        return content.transformEnvironment(\.ccTargetListeners) { list in
            if value is CCViewAlignedScrollTargetBehavior {
                list.append(CCTargetConfiguration(listener: state.listener, threshold: 0,
                    identify: { $0.id },
                    measure: { [weak state] in state?.measure($0, $1, $2) }))
            }
        }.background(CCScrollProbe { hook in
            hook.onUpdate.append { state.attach($0, paging: paging) }
            hook.onDetach.append { state.detach($0) }
            if !paging {
                hook.onPhase.append { _, phase, context in state.phase(phase, context, value, env) }
            }
        })
    }
}

struct CCDefaultAnchorModifier: ViewModifier {
    let anchor: UnitPoint?
    let roles: Set<Int>
    @State private var state = CCAnchorState()
    func body(content: Content) -> some View {
        let st = state, anchor = anchor, roles = roles
        return content.background(CCScrollProbe { hook in
            hook.onAttach.append { s in st.attach(s) }
            hook.onGeometry.append { s in st.schedule(s, anchor, roles) }
            hook.onDetach.append { s in st.detach(s) }
        })
    }
}

/// Explicit indicator margins are separate from the SwiftUI safe-area region.
/// Undo a prior contribution only on edges where it is still present.
private final class CCMarginState {
    private var vertical = Share()
    private var horizontal = Share()
    private var revision = 0
    struct Share {
        var written: UIEdgeInsets?
        var original = UIEdgeInsets.zero
        mutating func resolve(_ current: UIEdgeInsets, _ extra: UIEdgeInsets) -> UIEdgeInsets {
            if current.top != written?.top { original.top = current.top }
            if current.bottom != written?.bottom { original.bottom = current.bottom }
            if current.left != written?.left { original.left = current.left }
            if current.right != written?.right { original.right = current.right }
            let value = UIEdgeInsets(top: original.top + extra.top, left: original.left + extra.left,
                                     bottom: original.bottom + extra.bottom, right: original.right + extra.right)
            written = extra == .zero ? nil : value
            return value
        }
    }
    func schedule(_ s: UIScrollView, _ insets: UIEdgeInsets) {
        revision &+= 1
        let token = revision
        DispatchQueue.main.async { [weak self, weak s] in
            guard let self, let s, self.revision == token else { return }
            self.apply(s, insets)
        }
    }
    func clear(_ s: UIScrollView) {
        revision &+= 1
        apply(s, .zero)
    }
    private func apply(_ s: UIScrollView, _ extra: UIEdgeInsets) {
        let v = vertical.resolve(s.verticalScrollIndicatorInsets,
                                 .init(top: extra.top, left: 0, bottom: extra.bottom, right: 0))
        if v != s.verticalScrollIndicatorInsets { s.verticalScrollIndicatorInsets = v }
        let h = horizontal.resolve(s.horizontalScrollIndicatorInsets,
                                   .init(top: 0, left: extra.left, bottom: 0, right: extra.right))
        if h != s.horizontalScrollIndicatorInsets { s.horizontalScrollIndicatorInsets = h }
    }
}
/// What a safeAreaInset holds to make room on one edge. It has a size on both axes: a clear colour with only a width
/// is as tall as the space on offer, and a horizontal ScrollView that should hug its row then fills the screen.
func ccSpacer16(width: CGFloat = 0, height: CGFloat = 0) -> some View {
    Color.clear.frame(width: max(0, width), height: max(0, height)).allowsHitTesting(false)
}
// A page of a TabView has a hosting controller of its own on iOS 16, and the room made around the TabView stops there:
// neither safeAreaInset nor contentMargins outside reaches the lists inside, which then end behind a floating bar.
// Measure the safe area around the TabView, hand it to the pages of our Tab (Tabs18.swift), and let each page add what
// its own controller does not know about. Where the system passes it on, the difference is zero.
private struct CCTabSafeAreaKey: EnvironmentKey { static var defaultValue: EdgeInsets? { nil } }
extension EnvironmentValues {
    fileprivate var ccTabSafeArea: EdgeInsets? {
        get { self[CCTabSafeAreaKey.self] }
        set { self[CCTabSafeAreaKey.self] = newValue }
    }
}
private struct CCSafeAreaReader: View {
    @Binding var area: EdgeInsets?
    var body: some View {
        GeometryReader { p in
            Color.clear.onAppear { area = p.safeAreaInsets }.onChange(of: p.safeAreaInsets) { area = $0 }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
private struct CCTabSafeAreaSource: ViewModifier {
    let active: Bool
    @State private var area: EdgeInsets?
    func body(content: Content) -> some View {
        content.transformEnvironment(\.ccTabSafeArea) { if active { $0 = area } }
            .background { if active { CCSafeAreaReader(area: $area) } }
    }
}
struct CCPageSafeArea: ViewModifier {
    @Environment(\.ccTabSafeArea) private var outer
    @State private var own: EdgeInsets?
    private func missing(_ edge: KeyPath<EdgeInsets, CGFloat>) -> CGFloat {
        guard let outer, let own else { return 0 }
        return max(0, outer[keyPath: edge] - own[keyPath: edge])
    }
    func body(content: Content) -> some View {
        content.environment(\.ccTabSafeArea, nil)
            .safeAreaInset(edge: .top, spacing: 0) { ccSpacer16(height: missing(\.top)) }
            .safeAreaInset(edge: .bottom, spacing: 0) { ccSpacer16(height: missing(\.bottom)) }
            .background { if outer != nil { CCSafeAreaReader(area: $own) } }
    }
}

private let ccTabRootLock = NSLock()
private var ccTabRoots: [ObjectIdentifier: Bool] = [:]
/// Whether a view is a TabView, looking through modifiers and .id only.
private func ccIsTabRoot(_ type: Any.Type) -> Bool {
    let key = ObjectIdentifier(type)
    ccTabRootLock.lock(); defer { ccTabRootLock.unlock() }
    if let known = ccTabRoots[key] { return known }
    var name = Substring(_typeName(type, qualified: true))
    while let p = ["SwiftUI.ModifiedContent<", "SwiftUI.IDView<"].first(where: { name.hasPrefix($0) }) { name = name.dropFirst(p.count) }
    let found = name.hasPrefix("SwiftUI.TabView<")
    ccTabRoots[key] = found
    return found
}

struct CCContentMarginsModifier: ViewModifier {
    let insets: UIEdgeInsets
    let placement: Int
    var tabs = false
    @State private var state = CCMarginState()
    func body(content: Content) -> some View {
        let st = state, region = placement == 2 ? UIEdgeInsets.zero : insets
        let indicators = placement == 2 ? insets : UIEdgeInsets.zero
        // iOS 16 rewrites contentInset from its own region during subsequent
        // layouts, even after an asynchronous UIKit write. Give the margin to
        // SwiftUI instead. Keep all four wrappers stable across zero crossings
        // so changing a margin does not replace the list or its scroll state.
        return content
            .modifier(CCTabSafeAreaSource(active: tabs))
            .safeAreaInset(edge: .top, spacing: min(0, region.top)) {
                ccSpacer16(height: region.top)
            }
            .safeAreaInset(edge: .bottom, spacing: min(0, region.bottom)) {
                ccSpacer16(height: region.bottom)
            }
            .safeAreaInset(edge: .leading, spacing: min(0, region.left)) {
                ccSpacer16(width: region.left)
            }
            .safeAreaInset(edge: .trailing, spacing: min(0, region.right)) {
                ccSpacer16(width: region.right)
            }
            .background(CCScrollProbe { hook in
                hook.onUpdate.append { s in st.schedule(s, indicators) }
                hook.onDetach.append { s in st.clear(s) }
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
    public func onScrollTargetVisibilityChange<ID>(idType: ID.Type, threshold: Double = 0.5, _ action: @escaping ([ID]) -> Void) -> some View where ID: Hashable {
        modifier(CCTargetVisibility(threshold: threshold, action: action))
    }
    public func scrollPosition(_ position: Binding<CCScrollPosition>, anchor: UnitPoint? = nil) -> some View {
        modifier(CCScrollPositionModifier(position: position, anchor: anchor))
    }
    public func scrollPosition(id: Binding<(some Hashable)?>, anchor: UnitPoint? = nil) -> some View {
        modifier(CCScrollIDModifier(id: id, anchor: anchor))
    }
    @ViewBuilder public func scrollTargetBehavior(_ behavior: some CCScrollTargetBehavior) -> some View {
        let tracking = CCTargetBehaviorModifier(behavior: behavior)
        if behavior is CCPagingScrollTargetBehavior {
            CCProvidePageWidth(base: self).modifier(tracking)
        } else {
            modifier(tracking)
        }
    }
    public func contentMargins(_ edges: Edge.Set = .all, _ insets: EdgeInsets, for placement: CCContentMarginPlacement = .automatic) -> some View {
        modifier(CCContentMarginsModifier(insets: ccUIInsets(edges, insets), placement: placement.kind, tabs: ccIsTabRoot(Self.self)))
    }
    public func contentMargins(_ edges: Edge.Set = .all, _ length: CGFloat?, for placement: CCContentMarginPlacement = .automatic) -> some View {
        // A nil vertical scroll-content margin leaves the system's top and
        // bottom clearance in place. Adding the horizontal fallback here
        // also moves the clipping boundary of an overlaid scrolling header.
        let horizontal = length ?? 16
        let vertical = length ?? (placement.kind == CCContentMarginPlacement.scrollContent.kind ? 0 : 16)
        let values = EdgeInsets(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)
        return modifier(CCContentMarginsModifier(insets: ccUIInsets(edges, values), placement: placement.kind, tabs: ccIsTabRoot(Self.self)))
    }
    public func contentMargins(_ length: CGFloat, for placement: CCContentMarginPlacement = .automatic) -> some View {
        modifier(CCContentMarginsModifier(insets: UIEdgeInsets(top: length, left: length, bottom: length, right: length), placement: placement.kind, tabs: ccIsTabRoot(Self.self)))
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
    private var ccIdentityModifier: EmptyModifier { EmptyModifier() }

    public static func _makeVisualEffect(effect: _GraphValue<Self>, inputs: _ViewInputs,
                                         body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
        // No iOS 16 visual-effect graph node. Let the native identity
        // modifier forward the current graph and inputs to the child.
        EmptyModifier._makeView(modifier: effect[\.ccIdentityModifier],
                                inputs: inputs, body: body)
    }
}

/// One of our effects as an ordinary view modifier. The modifier's type follows from the effect's type alone, and every
/// step has a value that changes nothing. So the content gets one structure from the first frame on: before the geometry
/// is known it is shown without the effect, and it is not created a second time when the geometry arrives.
protocol CCStaticEffect: CCVisualEffect {
    associatedtype Mod: ViewModifier
    var mod: Mod { get }
    static var plain: Mod { get }
    /// `a` for t = 0, `b` for t = 1.
    static func mix(_ a: Mod, _ b: Mod, _ t: Double) -> Mod
}
protocol CCEffectStep: ViewModifier {
    static var plain: Self { get }
    func mixed(_ b: Self, _ t: Double) -> Self
}
private func ccMix(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * t }
private func ccMix(_ a: CGSize, _ b: CGSize, _ t: Double) -> CGSize { CGSize(width: ccMix(a.width, b.width, t), height: ccMix(a.height, b.height, t)) }
private func ccMix(_ a: UnitPoint, _ b: UnitPoint, _ t: Double) -> UnitPoint { UnitPoint(x: ccMix(a.x, b.x, t), y: ccMix(a.y, b.y, t)) }

public struct CCEmptyVisualEffect: CCStaticEffect {
    public init() {}
    public typealias AnimatableData = EmptyAnimatableData
    public var animatableData: EmptyAnimatableData { get { .init() } set {} }
    var mod: EmptyModifier { EmptyModifier() }
    static var plain: EmptyModifier { EmptyModifier() }
    static func mix(_ a: EmptyModifier, _ b: EmptyModifier, _ t: Double) -> EmptyModifier { a }
}

/// An effect with one more step.
struct CCEffectChain<Base: CCVisualEffect, Step: CCEffectStep>: CCVisualEffect, @unchecked Sendable {
    let base: Base
    let step: Step
    typealias AnimatableData = EmptyAnimatableData
    var animatableData: EmptyAnimatableData { get { .init() } set {} }
}
extension CCEffectChain: CCStaticEffect where Base: CCStaticEffect {
    var mod: ModifiedContent<Base.Mod, Step> { ModifiedContent(content: base.mod, modifier: step) }
    static var plain: ModifiedContent<Base.Mod, Step> { ModifiedContent(content: Base.plain, modifier: Step.plain) }
    static func mix(_ a: Mod, _ b: Mod, _ t: Double) -> Mod { ModifiedContent(content: Base.mix(a.content, b.content, t), modifier: a.modifier.mixed(b.modifier, t)) }
}

private struct CCOffsetStep: CCEffectStep {
    var value = CGSize.zero
    static var plain: Self { .init() }
    func mixed(_ b: Self, _ t: Double) -> Self { .init(value: ccMix(value, b.value, t)) }
    func body(content: Content) -> some View { content.offset(value) }
}
private struct CCScaleStep: CCEffectStep {
    var value = CGSize(width: 1, height: 1), anchor = UnitPoint.center
    static var plain: Self { .init() }
    func mixed(_ b: Self, _ t: Double) -> Self { .init(value: ccMix(value, b.value, t), anchor: ccMix(anchor, b.anchor, t)) }
    func body(content: Content) -> some View { content.scaleEffect(value, anchor: anchor) }
}
private struct CCOpacityStep: CCEffectStep {
    var value = 1.0
    static var plain: Self { .init() }
    func mixed(_ b: Self, _ t: Double) -> Self { .init(value: ccMix(value, b.value, t)) }
    func body(content: Content) -> some View { content.opacity(value) }
}
private struct CCBlurStep: CCEffectStep {
    var radius: CGFloat = 0, opaque = false
    static var plain: Self { .init() }
    func mixed(_ b: Self, _ t: Double) -> Self { .init(radius: ccMix(radius, b.radius, t), opaque: t < 0.5 ? opaque : b.opaque) }
    func body(content: Content) -> some View { content.blur(radius: radius, opaque: opaque) }
}
private struct CCRotationStep: CCEffectStep {
    var angle = Angle.zero, anchor = UnitPoint.center
    static var plain: Self { .init() }
    func mixed(_ b: Self, _ t: Double) -> Self { .init(angle: .radians(ccMix(angle.radians, b.angle.radians, t)), anchor: ccMix(anchor, b.anchor, t)) }
    func body(content: Content) -> some View { content.rotationEffect(angle, anchor: anchor) }
}
private struct CCBrightnessStep: CCEffectStep {
    var value = 0.0
    static var plain: Self { .init() }
    func mixed(_ b: Self, _ t: Double) -> Self { .init(value: ccMix(value, b.value, t)) }
    func body(content: Content) -> some View { content.brightness(value) }
}
private struct CCSaturationStep: CCEffectStep {
    var value = 1.0
    static var plain: Self { .init() }
    func mixed(_ b: Self, _ t: Double) -> Self { .init(value: ccMix(value, b.value, t)) }
    func body(content: Content) -> some View { content.saturation(value) }
}
private struct CCGrayscaleStep: CCEffectStep {
    var value = 0.0
    static var plain: Self { .init() }
    func mixed(_ b: Self, _ t: Double) -> Self { .init(value: ccMix(value, b.value, t)) }
    func body(content: Content) -> some View { content.grayscale(value) }
}
private struct CCTransformStep: CCEffectStep {
    var value = CGAffineTransform.identity
    static var plain: Self { .init() }
    func mixed(_ b: Self, _ t: Double) -> Self {
        let v = b.value
        return .init(value: .init(a: ccMix(value.a, v.a, t), b: ccMix(value.b, v.b, t), c: ccMix(value.c, v.c, t), d: ccMix(value.d, v.d, t), tx: ccMix(value.tx, v.tx, t), ty: ccMix(value.ty, v.ty, t)))
    }
    func body(content: Content) -> some View { content.transformEffect(value) }
}

extension CCVisualEffect {
    public func offset(_ offset: CGSize) -> some CCVisualEffect { CCEffectChain(base: self, step: CCOffsetStep(value: offset)) }
    public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some CCVisualEffect { CCEffectChain(base: self, step: CCOffsetStep(value: CGSize(width: x, height: y))) }
    public func scaleEffect(_ scale: CGSize, anchor: UnitPoint = .center) -> some CCVisualEffect { CCEffectChain(base: self, step: CCScaleStep(value: scale, anchor: anchor)) }
    public func scaleEffect(_ scale: CGFloat, anchor: UnitPoint = .center) -> some CCVisualEffect { CCEffectChain(base: self, step: CCScaleStep(value: CGSize(width: scale, height: scale), anchor: anchor)) }
    public func scaleEffect(x: CGFloat = 1.0, y: CGFloat = 1.0, anchor: UnitPoint = .center) -> some CCVisualEffect { CCEffectChain(base: self, step: CCScaleStep(value: CGSize(width: x, height: y), anchor: anchor)) }
    public func opacity(_ opacity: Double) -> some CCVisualEffect { CCEffectChain(base: self, step: CCOpacityStep(value: opacity)) }
    public func blur(radius: CGFloat, opaque: Bool = false) -> some CCVisualEffect { CCEffectChain(base: self, step: CCBlurStep(radius: radius, opaque: opaque)) }
    public func rotationEffect(_ angle: Angle, anchor: UnitPoint = .center) -> some CCVisualEffect { CCEffectChain(base: self, step: CCRotationStep(angle: angle, anchor: anchor)) }
    public func brightness(_ amount: Double) -> some CCVisualEffect { CCEffectChain(base: self, step: CCBrightnessStep(value: amount)) }
    public func saturation(_ amount: Double) -> some CCVisualEffect { CCEffectChain(base: self, step: CCSaturationStep(value: amount)) }
    public func grayscale(_ amount: Double) -> some CCVisualEffect { CCEffectChain(base: self, step: CCGrayscaleStep(value: amount)) }
    public func transformEffect(_ transform: CGAffineTransform) -> some CCVisualEffect { CCEffectChain(base: self, step: CCTransformStep(value: transform)) }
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
        enum Kind { case visible(Double), centered }
        let kind: Kind
        var distance: Double = 0
        public static let visible = Threshold(kind: .visible(1))
        public static let hidden = Threshold(kind: .visible(0))
        public static var centered: Threshold { Threshold(kind: .centered) }
        public static func visible(_ amount: Double) -> Threshold { Threshold(kind: .visible(amount)) }
        public func interpolated(towards other: Threshold, amount: Double) -> Threshold {
            if case .visible(let a) = kind, case .visible(let b) = other.kind {
                return Threshold(kind: .visible(a + (b - a) * amount), distance: distance + (other.distance - distance) * amount)
            }
            return amount < 0.5 ? self : other
        }
        public func inset(by distance: Double) -> Threshold { Threshold(kind: kind, distance: self.distance + distance) }
        /// 0 while the item is far enough inside the visible part, up to 1 when it has left it. Negative at the leading
        /// or top end. Measured on iOS 18 (native/ScrollSpaces.swift): the end is where the item is just hidden.
        func progress(_ item: ClosedRange<CGFloat>, in port: ClosedRange<CGFloat>) -> Double {
            let size = item.upperBound - item.lowerBound
            func part(_ hidden: CGFloat) -> Double {    // hidden: how far the item reaches over this edge
                let start: CGFloat
                switch kind {
                case .visible(let v): start = size * (1 - v) - distance
                case .centered: start = (size - (port.upperBound - port.lowerBound)) / 2
                }
                guard size > start else { return hidden >= size ? 1 : 0 }
                return min(max((hidden - start) / (size - start), 0), 1)
            }
            let top = part(port.lowerBound - item.lowerBound), bottom = part(item.upperBound - port.upperBound)
            return top > bottom ? -top : bottom
        }
    }
    enum Kind { case identity, interactive(CCUnitCurve), animated(Animation) }
    var kind: Kind
    var threshold: Threshold
    public static func animated(_ animation: Animation = .default) -> CCScrollTransitionConfiguration { .init(kind: .animated(animation), threshold: .visible(0.5)) }
    public static let animated = CCScrollTransitionConfiguration(kind: .animated(.default), threshold: .visible(0.5))
    public static func interactive(timingCurve: CCUnitCurve = .easeInOut) -> CCScrollTransitionConfiguration { .init(kind: .interactive(timingCurve), threshold: .visible) }
    public static let interactive = CCScrollTransitionConfiguration(kind: .interactive(.easeInOut), threshold: .visible)
    public static let identity = CCScrollTransitionConfiguration(kind: .identity, threshold: .visible)
    public func animation(_ animation: Animation) -> CCScrollTransitionConfiguration {
        if case .interactive = kind { return self }     // still follows the finger; only the extra smoothing is left out
        return .init(kind: .animated(animation), threshold: threshold)
    }
    public func threshold(_ threshold: Threshold) -> CCScrollTransitionConfiguration { .init(kind: kind, threshold: threshold) }
}

/// visualEffect needs the view's own GeometryProxy: read it in a background GeometryReader.
struct CCProxyKey: PreferenceKey {
    // Everything an effect can read of its own view, exactly: an effect may switch at any position.
    struct Box: Equatable { let proxy: GeometryProxy?; let frame: CGRect; var insets = EdgeInsets()
        static func == (a: Box, b: Box) -> Bool { a.frame == b.frame && a.insets == b.insets && (a.proxy == nil) == (b.proxy == nil) } }
    static var defaultValue = Box(proxy: nil, frame: .zero)
    // A child without a value of its own (every AnyView) still takes part, with the default. It must not replace a real one.
    static func reduce(value: inout Box, nextValue: () -> Box) { let next = nextValue(); if next.proxy != nil { value = next } }
}
/// Finds the scroll views around the place it is put in, and tells when their insets or size change.
private struct CCNearScrollProbe: UIViewRepresentable {
    let found: (CCNearScroll) -> Void, changed: () -> Void
    final class Probe: UIView {
        var found: ((CCNearScroll) -> Void)?, changed: (() -> Void)?
        private var seen: [ObjectIdentifier] = [], observations: [NSKeyValueObservation] = [], known = false
        override func didMoveToWindow() { super.didMoveToWindow(); look() }
        override func layoutSubviews() { super.layoutSubviews(); look() }
        func look() {
            guard window != nil else { stop(); return }
            let near = CCNearScroll(around: self), ids = near.views.map { ObjectIdentifier($0) }
            guard !known || ids != seen else { return }
            known = true; seen = ids
            observations = near.views.flatMap { s -> [NSKeyValueObservation] in
                var last = (s.bounds.size, s.adjustedContentInset)
                let check: (UIScrollView) -> Void = { [weak self] s in
                    let now = (s.bounds.size, s.adjustedContentInset)
                    guard now != last else { return }
                    last = now
                    self?.changed?()
                }
                return [s.observe(\.bounds) { s, _ in check(s) }, s.observe(\.contentInset) { s, _ in check(s) }, s.observe(\.adjustedContentInset) { s, _ in check(s) }]
            }
            found?(near)
        }
        func stop() { observations = []; known = false }
    }
    func makeUIView(context: Context) -> Probe {
        let v = Probe(frame: .zero)
        v.isUserInteractionEnabled = false; v.isHidden = true
        return v
    }
    func updateUIView(_ v: Probe, context: Context) { v.found = found; v.changed = changed }
    static func dismantleUIView(_ v: Probe, coordinator: ()) { v.found = nil; v.changed = nil; v.stop() }
}

/// A modifier computed from the view's own geometry and, if it asks for them, from the scroll views around the view.
/// `plain` stands in until those are known; it has the same type, so the content is created once.
private struct CCGeometryEffect<M: ViewModifier>: ViewModifier {
    let plain: M
    var animation: Animation? = nil
    var step: ((GeometryProxy) -> Double)? = nil        // with an animation: what it runs for
    let make: (GeometryProxy) -> M
    @State private var proxy: GeometryProxy?
    @State private var near: CCNearScroll?
    @State private var changes = 0
    @State private var probes = false
    private func value<T>(_ make: (GeometryProxy) -> T) -> T? {
        proxy.flatMap { p in CCScrollSpaceUse.known(near) { make(p) } }
    }
    func body(content: Content) -> some View {
        let _ = changes, now = value(make)
        // No value although the geometry is there: the effect needs the scroll views. Look for them from now on.
        let look = probes || proxy != nil && now == nil
        // Read the layout frame outside the visual transform. Measuring an
        // offset inside itself can feed the offset back into the next update.
        content.transformPreference(CCProxyKey.self) { $0 = CCProxyKey.defaultValue }
            .modifier(now ?? plain)
            .animation(animation, value: step.flatMap { value($0) } ?? 0)
            .background(GeometryReader { p in
                Color.clear.preference(key: CCProxyKey.self, value: .init(proxy: p, frame: p.frame(in: .global), insets: p.safeAreaInsets))
            })
            .background { if look { CCNearScrollProbe(found: { near = $0; probes = true }, changed: { changes += 1 }) } }
            .onPreferenceChange(CCProxyKey.self) { proxy = $0.proxy }
    }
}

struct CCVisualEffectModifier<E: CCVisualEffect>: ViewModifier {
    let effect: @Sendable (CCEmptyVisualEffect, GeometryProxy) -> E
    func body(content: Content) -> some View {
        func open<S: CCStaticEffect>(_: S.Type) -> AnyView {
            AnyView(content.modifier(CCGeometryEffect(plain: S.plain) { (effect(CCEmptyVisualEffect(), $0) as? S)?.mod ?? S.plain }))
        }
        return (E.self as? any CCStaticEffect.Type).map { open($0) } ?? AnyView(content)
    }
}

struct CCScrollTransitionModifier<E: CCVisualEffect>: ViewModifier {
    let leading: CCScrollTransitionConfiguration, trailing: CCScrollTransitionConfiguration, axis: Axis?
    let transition: @Sendable (CCEmptyVisualEffect, CCScrollTransitionPhase) -> E
    /// -1 (gone at the leading end) ... 0 (in place) ... 1, before the timing curve.
    private func progress(_ p: GeometryProxy) -> Double {
        guard let s = CCScrollSpaceUse.view(axis.map { $0 == .vertical ? .vertical : .horizontal } ?? .nearest) else { return 0 }
        let f = p.frame(in: .global), port = CCNearScroll.viewport(s)
        let vertical = axis.map { $0 == .vertical } ?? CCNearScroll.axes(s).contains(.vertical)
        guard port.width > 0, port.height > 0 else { return 0 }
        let item = vertical ? f.minY...f.maxY : f.minX...f.maxX, seen = vertical ? port.minY...port.maxY : port.minX...port.maxX
        let a = leading.threshold.progress(item, in: seen), b = trailing.threshold.progress(item, in: seen)
        return a < 0 ? a : max(b, 0)
    }
    func body(content: Content) -> some View {
        func open<S: CCStaticEffect>(_: S.Type) -> AnyView {
            func mod(_ phase: CCScrollTransitionPhase) -> S.Mod { (transition(CCEmptyVisualEffect(), phase) as? S)?.mod ?? S.plain }
            let rest = mod(.identity), top = mod(.topLeading), bottom = mod(.bottomTrailing)
            var animation: Animation?
            for c in [leading, trailing] { if case .animated(let a) = c.kind { animation = a } }
            func amount(_ p: GeometryProxy) -> Double {
                let t = progress(p)
                switch (t < 0 ? leading : trailing).kind {
                case .identity: return 0
                case .interactive(let curve): return (1 - curve.value(at: 1 - abs(t))) * (t < 0 ? -1 : 1)      // the curve runs from gone to in place
                case .animated: return t == 0 ? 0 : t < 0 ? -1 : 1
                }
            }
            return AnyView(content.modifier(CCGeometryEffect(plain: rest, animation: animation, step: animation == nil ? nil : amount) { p in
                let t = amount(p)
                return S.mix(rest, t < 0 ? top : bottom, abs(t))
            }))
        }
        return (E.self as? any CCStaticEffect.Type).map { open($0) } ?? AnyView(content)
    }
}

extension View {
    public func visualEffect(_ effect: @escaping @Sendable (CCEmptyVisualEffect, GeometryProxy) -> some CCVisualEffect) -> some View {
        modifier(CCVisualEffectModifier(effect: effect))
    }
    public func scrollTransition(_ configuration: CCScrollTransitionConfiguration = .interactive, axis: Axis? = nil,
                                 transition: @escaping @Sendable (CCEmptyVisualEffect, CCScrollTransitionPhase) -> some CCVisualEffect) -> some View {
        modifier(CCScrollTransitionModifier(leading: configuration, trailing: configuration, axis: axis, transition: transition))
    }
    public func scrollTransition(topLeading: CCScrollTransitionConfiguration, bottomTrailing: CCScrollTransitionConfiguration, axis: Axis? = nil,
                                 transition: @escaping @Sendable (CCEmptyVisualEffect, CCScrollTransitionPhase) -> some CCVisualEffect) -> some View {
        modifier(CCScrollTransitionModifier(leading: topLeading, trailing: bottomTrailing, axis: axis, transition: transition))
    }
}
