// iOS 17 keyframe & phase animation (aliased to CC*). Keyframes are evaluated here (linear / cubic / spring /
// move segments per key path) and driven by a TimelineView, so keyframe animations really play on iOS 16.
// Protocol requirements are declared in SDK order (the app's builders produce types conforming to them).
import SwiftUI

// MARK: - resolved form

struct CCKFSegment<Value> {
    enum Kind { case move, linear(CCUnitCurve), cubic, spring(CCSpring, Double?) }
    let to: Value
    let duration: Double
    let kind: Kind
}

public struct CC_ResolvedKeyframeTrackContent<Value: Animatable> {
    var segments: [CCKFSegment<Value>] = []
}

public struct CC_ResolvedKeyframes<Value> {
    var tracks: [(duration: Double, apply: (inout Value, Double) -> Void)] = []
    var duration: Double { tracks.map(\.duration).max() ?? 0 }
    func value(_ initial: Value, at t: Double) -> Value {
        var v = initial
        for tr in tracks { tr.apply(&v, t) }
        return v
    }
}

func ccLerp<V: Animatable>(_ a: V, _ b: V, _ f: Double) -> V {
    var r = a
    var d = b.animatableData - a.animatableData
    d.scale(by: f)
    r.animatableData = a.animatableData + d
    return r
}

func ccEvalTrack<V: Animatable>(_ segs: [CCKFSegment<V>], start: V, t: Double) -> V {
    var from = start, t0 = 0.0
    for s in segs {
        let d = s.duration
        if t < t0 + d && d > 0 {
            let local = (t - t0) / d
            switch s.kind {
            case .move: return s.to
            case .linear(let c): return ccLerp(from, s.to, c.value(at: local))
            case .cubic: return ccLerp(from, s.to, local * local * (3 - 2 * local))
            case .spring(let sp, _): return ccLerp(from, s.to, sp.scalarValue(t - t0).0)
            }
        }
        from = s.to; t0 += d
    }
    return from
}

// MARK: - protocols

public protocol CCKeyframeTrackContent<Value> {
    associatedtype Value: Animatable = Self.Body.Value
    associatedtype Body: CCKeyframeTrackContent
    @CCKeyframeTrackContentBuilder<Self.Value> var body: Self.Body { get }
    func _resolve(into resolved: inout CC_ResolvedKeyframeTrackContent<Self.Value>)
}
extension CCKeyframeTrackContent where Self.Value == Self.Body.Value {
    public func _resolve(into resolved: inout CC_ResolvedKeyframeTrackContent<Self.Value>) { body._resolve(into: &resolved) }
}

public protocol CCKeyframes<Value> {
    associatedtype Value = Self.Body.Value
    associatedtype Body: CCKeyframes
    @CCKeyframesBuilder<Self.Value> var body: Self.Body { get }
    func _resolve(into resolved: inout CC_ResolvedKeyframes<Self.Value>, initialValue: Self.Value, initialVelocity: Self.Value?)
}
extension CCKeyframes where Self.Value == Self.Body.Value {
    public func _resolve(into resolved: inout CC_ResolvedKeyframes<Self.Value>, initialValue: Self.Value, initialVelocity: Self.Value?) {
        body._resolve(into: &resolved, initialValue: initialValue, initialVelocity: initialVelocity)
    }
}

// MARK: - leaf keyframes (Body == Self; _resolve does the work)

public struct CCLinearKeyframe<Value: Animatable>: CCKeyframeTrackContent {
    let to: Value, duration: Double, curve: CCUnitCurve
    public init(_ to: Value, duration: TimeInterval, timingCurve: CCUnitCurve = .linear) { self.to = to; self.duration = duration; curve = timingCurve }
    public var body: Self { self }
    public func _resolve(into resolved: inout CC_ResolvedKeyframeTrackContent<Value>) {
        resolved.segments.append(CCKFSegment(to: to, duration: duration, kind: .linear(curve)))
    }
}

public struct CCSpringKeyframe<Value: Animatable>: CCKeyframeTrackContent {
    let to: Value, duration: Double?, spring: CCSpring
    public init(_ to: Value, duration: TimeInterval? = nil, spring: CCSpring = CCSpring(), startVelocity: Value? = nil) {
        self.to = to; self.duration = duration; self.spring = spring
    }
    public var body: Self { self }
    public func _resolve(into resolved: inout CC_ResolvedKeyframeTrackContent<Value>) {
        resolved.segments.append(CCKFSegment(to: to, duration: duration ?? spring.settlingDuration, kind: .spring(spring, duration)))
    }
}

public struct CCCubicKeyframe<Value: Animatable>: CCKeyframeTrackContent {
    let to: Value, duration: Double
    public init(_ to: Value, duration: TimeInterval, startVelocity: Value? = nil, endVelocity: Value? = nil) { self.to = to; self.duration = duration }
    public var body: Self { self }
    public func _resolve(into resolved: inout CC_ResolvedKeyframeTrackContent<Value>) {
        resolved.segments.append(CCKFSegment(to: to, duration: duration, kind: .cubic))
    }
}

public struct CCMoveKeyframe<Value: Animatable>: CCKeyframeTrackContent {
    let to: Value
    public init(_ to: Value) { self.to = to }
    public var body: Self { self }
    public func _resolve(into resolved: inout CC_ResolvedKeyframeTrackContent<Value>) {
        resolved.segments.append(CCKFSegment(to: to, duration: 0, kind: .move))
    }
}

// MARK: - builder helper contents

public struct CCKFEmptyContent<Value: Animatable>: CCKeyframeTrackContent {
    public var body: Self { self }
    public func _resolve(into resolved: inout CC_ResolvedKeyframeTrackContent<Value>) {}
}
public struct CCKFSequence<Value: Animatable, A: CCKeyframeTrackContent, B: CCKeyframeTrackContent>: CCKeyframeTrackContent
    where A.Value == Value, B.Value == Value {
    let a: A, b: B
    public var body: Self { self }
    public func _resolve(into resolved: inout CC_ResolvedKeyframeTrackContent<Value>) { a._resolve(into: &resolved); b._resolve(into: &resolved) }
}
public struct CCKFArray<Value: Animatable, C: CCKeyframeTrackContent>: CCKeyframeTrackContent where C.Value == Value {
    let items: [C]
    public var body: Self { self }
    public func _resolve(into resolved: inout CC_ResolvedKeyframeTrackContent<Value>) { for i in items { i._resolve(into: &resolved) } }
}
public struct CCKFEmptyKeyframes<Value>: CCKeyframes {
    public var body: Self { self }
    public func _resolve(into resolved: inout CC_ResolvedKeyframes<Value>, initialValue: Value, initialVelocity: Value?) {}
}
public struct CCKFParallel<Value, A: CCKeyframes, B: CCKeyframes>: CCKeyframes where A.Value == Value, B.Value == Value {
    let a: A, b: B
    public var body: Self { self }
    public func _resolve(into resolved: inout CC_ResolvedKeyframes<Value>, initialValue: Value, initialVelocity: Value?) {
        a._resolve(into: &resolved, initialValue: initialValue, initialVelocity: initialVelocity)
        b._resolve(into: &resolved, initialValue: initialValue, initialVelocity: initialVelocity)
    }
}

// MARK: - KeyframeTrack

public struct CCKeyframeTrack<Root, V, Content: CCKeyframeTrackContent>: CCKeyframes where V == Content.Value {
    public typealias Value = Root
    let keyPath: WritableKeyPath<Root, V>
    let content: Content
    public init(@CCKeyframeTrackContentBuilder<Root> content: () -> Content) where Root == V {
        keyPath = \Root.self; self.content = content()
    }
    public init(_ keyPath: WritableKeyPath<Root, V>, @CCKeyframeTrackContentBuilder<V> content: () -> Content) {
        self.keyPath = keyPath; self.content = content()
    }
    public var body: Self { self }
    public func _resolve(into resolved: inout CC_ResolvedKeyframes<Root>, initialValue: Root, initialVelocity: Root?) {
        var r = CC_ResolvedKeyframeTrackContent<V>()
        content._resolve(into: &r)
        let segs = r.segments, kp = keyPath
        let start = initialValue[keyPath: kp]
        resolved.tracks.append((segs.reduce(0) { $0 + $1.duration }, { root, t in root[keyPath: kp] = ccEvalTrack(segs, start: start, t: t) }))
    }
}

// MARK: - builders

@resultBuilder public struct CCKeyframeTrackContentBuilder<Value: Animatable> {
    public static func buildExpression<K: CCKeyframeTrackContent>(_ expression: K) -> K where Value == K.Value { expression }
    public static func buildArray(_ components: [some CCKeyframeTrackContent<Value>]) -> some CCKeyframeTrackContent<Value> {
        CCKFArray(items: components)
    }
    public static func buildEither<First: CCKeyframeTrackContent, Second: CCKeyframeTrackContent>(first component: First)
        -> CCKeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second> where Value == First.Value, First.Value == Second.Value {
        .init(storage: .first(component))
    }
    public static func buildEither<First: CCKeyframeTrackContent, Second: CCKeyframeTrackContent>(second component: Second)
        -> CCKeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second> where Value == First.Value, First.Value == Second.Value {
        .init(storage: .second(component))
    }
    public static func buildPartialBlock<K: CCKeyframeTrackContent>(first: K) -> K where Value == K.Value { first }
    public static func buildPartialBlock(accumulated: some CCKeyframeTrackContent<Value>, next: some CCKeyframeTrackContent<Value>) -> some CCKeyframeTrackContent<Value> {
        CCKFSequence(a: accumulated, b: next)
    }
    public static func buildBlock() -> some CCKeyframeTrackContent<Value> { CCKFEmptyContent<Value>() }
}

extension CCKeyframeTrackContentBuilder {
    public struct Conditional<ConditionalValue, First: CCKeyframeTrackContent, Second: CCKeyframeTrackContent>: CCKeyframeTrackContent
        where ConditionalValue == First.Value, First.Value == Second.Value {
        enum Storage { case first(First), second(Second) }
        let storage: Storage
        public typealias Value = ConditionalValue
        public var body: Self { self }
        public func _resolve(into resolved: inout CC_ResolvedKeyframeTrackContent<ConditionalValue>) {
            switch storage {
            case .first(let f): f._resolve(into: &resolved)
            case .second(let s): s._resolve(into: &resolved)
            }
        }
    }
}

@resultBuilder public struct CCKeyframesBuilder<Value> {
    public static func buildExpression<K: CCKeyframeTrackContent>(_ expression: K) -> K where Value == K.Value { expression }
    public static func buildArray(_ components: [some CCKeyframeTrackContent<Value>]) -> some CCKeyframeTrackContent<Value> {
        CCKFArray(items: components)
    }
    public static func buildEither<First: CCKeyframeTrackContent, Second: CCKeyframeTrackContent>(first component: First)
        -> CCKeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second> where Value == First.Value, First.Value == Second.Value {
        .init(storage: .first(component))
    }
    public static func buildEither<First: CCKeyframeTrackContent, Second: CCKeyframeTrackContent>(second component: Second)
        -> CCKeyframeTrackContentBuilder<Value>.Conditional<Value, First, Second> where Value == First.Value, First.Value == Second.Value {
        .init(storage: .second(component))
    }
    public static func buildPartialBlock<K: CCKeyframeTrackContent>(first: K) -> K where Value == K.Value { first }
    public static func buildPartialBlock(accumulated: some CCKeyframeTrackContent<Value>, next: some CCKeyframeTrackContent<Value>) -> some CCKeyframeTrackContent<Value> {
        CCKFSequence(a: accumulated, b: next)
    }
    public static func buildBlock() -> some CCKeyframeTrackContent<Value> where Value: Animatable { CCKFEmptyContent<Value>() }
    public static func buildFinalResult<Content: CCKeyframeTrackContent>(_ component: Content) -> CCKeyframeTrack<Value, Value, Content>
        where Value == Content.Value {
        CCKeyframeTrack(content: { component })
    }
    public static func buildExpression<Content: CCKeyframes>(_ expression: Content) -> Content where Value == Content.Value { expression }
    public static func buildPartialBlock<Content: CCKeyframes>(first: Content) -> Content where Value == Content.Value { first }
    public static func buildPartialBlock(accumulated: some CCKeyframes<Value>, next: some CCKeyframes<Value>) -> some CCKeyframes<Value> {
        CCKFParallel(a: accumulated, b: next)
    }
    public static func buildBlock() -> some CCKeyframes<Value> { CCKFEmptyKeyframes<Value>() }
    public static func buildFinalResult<Content: CCKeyframes>(_ component: Content) -> Content where Value == Content.Value { component }
}

// MARK: - timeline & animator

public struct CCKeyframeTimeline<Value> {
    let initial: Value
    let resolved: CC_ResolvedKeyframes<Value>
    public init(initialValue: Value, @CCKeyframesBuilder<Value> content: () -> some CCKeyframes<Value>) {
        initial = initialValue
        var r = CC_ResolvedKeyframes<Value>()
        content()._resolve(into: &r, initialValue: initialValue, initialVelocity: nil)
        resolved = r
    }
    public var duration: TimeInterval { resolved.duration }
    public func value(time: Double) -> Value { resolved.value(initial, at: time) }
    public func value(progress: Double) -> Value { resolved.value(initial, at: progress * duration) }
}

struct CCAnyEquatable: Equatable {
    let value: Any
    let eq: (Any) -> Bool
    init<T: Equatable>(_ v: T) { value = v; eq = { ($0 as? T) == v } }
    static func == (a: CCAnyEquatable, b: CCAnyEquatable) -> Bool { a.eq(b.value) }
}

struct CCKeyframeDriver<Value, Content: View>: View {
    let initial: Value
    let trigger: CCAnyEquatable?
    let repeating: Bool
    let content: (Value) -> Content
    let resolve: (Value) -> CC_ResolvedKeyframes<Value>
    @State private var start: Date?
    @State private var plan: CC_ResolvedKeyframes<Value>?

    var body: some View {
        TimelineView(.animation(paused: start == nil)) { ctx in
            content(current(ctx.date))
        }
        .onAppear { if trigger == nil { begin() } }
        .onChange(of: trigger) { _ in begin() }
    }
    func begin() { plan = resolve(initial); start = Date() }
    func current(_ now: Date) -> Value {
        guard let s = start, let p = plan else { return initial }
        var t = now.timeIntervalSince(s)
        let d = p.duration
        if repeating && d > 0 { t = t.truncatingRemainder(dividingBy: d) }
        else if t >= d {
            DispatchQueue.main.async { if !repeating { start = nil } }
            return trigger == nil ? p.value(initial, at: d) : initial
        }
        return p.value(initial, at: t)
    }
}

public struct CCKeyframeAnimator<Value, KeyframePath: CCKeyframes, Content: View>: View where Value == KeyframePath.Value {
    let driver: CCKeyframeDriver<Value, Content>
    public init(initialValue: Value, trigger: some Equatable, @ViewBuilder content: @escaping (Value) -> Content,
                @CCKeyframesBuilder<Value> keyframes: @escaping (Value) -> KeyframePath) {
        driver = CCKeyframeDriver(initial: initialValue, trigger: CCAnyEquatable(trigger), repeating: false, content: content) { v in
            var r = CC_ResolvedKeyframes<Value>(); keyframes(v)._resolve(into: &r, initialValue: v, initialVelocity: nil); return r
        }
    }
    public init(initialValue: Value, repeating: Bool = true, @ViewBuilder content: @escaping (Value) -> Content,
                @CCKeyframesBuilder<Value> keyframes: @escaping (Value) -> KeyframePath) {
        driver = CCKeyframeDriver(initial: initialValue, trigger: nil, repeating: repeating, content: content) { v in
            var r = CC_ResolvedKeyframes<Value>(); keyframes(v)._resolve(into: &r, initialValue: v, initialVelocity: nil); return r
        }
    }
    public var body: some View { driver }
}

extension View {
    public func keyframeAnimator<Value>(initialValue: Value, trigger: some Equatable,
                                        @ViewBuilder content: @escaping @Sendable (CCPlaceholderContentView<Self>, Value) -> some View,
                                        @CCKeyframesBuilder<Value> keyframes: @escaping (Value) -> some CCKeyframes<Value>) -> some View {
        let me = CCPlaceholderContentView<Self>(content: AnyView(self))
        return CCKeyframeAnimator(initialValue: initialValue, trigger: trigger, content: { v in content(me, v) }, keyframes: keyframes)
    }
    public func keyframeAnimator<Value>(initialValue: Value, repeating: Bool = true,
                                        @ViewBuilder content: @escaping @Sendable (CCPlaceholderContentView<Self>, Value) -> some View,
                                        @CCKeyframesBuilder<Value> keyframes: @escaping (Value) -> some CCKeyframes<Value>) -> some View {
        let me = CCPlaceholderContentView<Self>(content: AnyView(self))
        return CCKeyframeAnimator(initialValue: initialValue, repeating: repeating, content: { v in content(me, v) }, keyframes: keyframes)
    }
}

// MARK: - PhaseAnimator (fixed 0.45 s per phase: iOS 16 cannot read an Animation's duration)

struct CCPhaseDriver<Phase: Equatable, Content: View>: View {
    let phases: [Phase]
    let trigger: CCAnyEquatable?
    let content: (Phase) -> Content
    let animation: (Phase) -> Animation?
    @State private var index = 0
    @State private var generation = 0

    var body: some View {
        Group { if !phases.isEmpty { content(phases[min(index, phases.count - 1)]) } }
            .onAppear { if trigger == nil { run(loop: true) } }
            .onChange(of: trigger) { _ in run(loop: false) }
    }
    func run(loop: Bool) {
        guard phases.count > 1 else { return }
        generation += 1
        let gen = generation
        func step(_ i: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                guard gen == generation else { return }
                var next = i + 1
                if next >= phases.count { if loop { next = 0 } else { withAnimation(animation(phases[0])) { index = 0 }; return } }
                withAnimation(animation(phases[next])) { index = next }
                step(next)
            }
        }
        withAnimation(animation(phases[1])) { index = 1 }
        step(1)
    }
}

public struct CCPhaseAnimator<Phase: Equatable, Content: View>: View {
    let driver: CCPhaseDriver<Phase, Content>
    public init(_ phases: some Sequence<Phase>, trigger: some Equatable, @ViewBuilder content: @escaping (Phase) -> Content,
                animation: @escaping (Phase) -> Animation? = { _ in .default }) {
        driver = CCPhaseDriver(phases: Array(phases), trigger: CCAnyEquatable(trigger), content: content, animation: animation)
    }
    public init(_ phases: some Sequence<Phase>, @ViewBuilder content: @escaping (Phase) -> Content,
                animation: @escaping (Phase) -> Animation? = { _ in .default }) {
        driver = CCPhaseDriver(phases: Array(phases), trigger: nil, content: content, animation: animation)
    }
    @MainActor @preconcurrency public var body: some View { driver }
}

extension View {
    public func phaseAnimator<Phase: Equatable>(_ phases: some Sequence<Phase>, trigger: some Equatable,
                                                @ViewBuilder content: @escaping (CCPlaceholderContentView<Self>, Phase) -> some View,
                                                animation: @escaping (Phase) -> Animation? = { _ in .default }) -> some View {
        let me = CCPlaceholderContentView<Self>(content: AnyView(self))
        return CCPhaseAnimator(phases, trigger: trigger, content: { p in content(me, p) }, animation: animation)
    }
    public func phaseAnimator<Phase: Equatable>(_ phases: some Sequence<Phase>,
                                                @ViewBuilder content: @escaping (CCPlaceholderContentView<Self>, Phase) -> some View,
                                                animation: @escaping (Phase) -> Animation? = { _ in .default }) -> some View {
        let me = CCPlaceholderContentView<Self>(content: AnyView(self))
        return CCPhaseAnimator(phases, content: { p in content(me, p) }, animation: animation)
    }
}
