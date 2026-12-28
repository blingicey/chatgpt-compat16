// iOS 17/18 animation & transition API, aliased onto CC* (see tools/aliases.py: every SwiftUI.<Name> that we
// define as GPTCompat16.CC<Name> is mapped automatically).
//  - Spring: real damped-oscillator maths (the app uses it for its own interpolation too).
//  - Transition protocol + the built-in transitions: converted to iOS 16 AnyTransition (native ones where
//    iOS 16 has an equivalent, otherwise a phase modifier that calls the transition's body).
//  - CustomAnimation / TransactionKey: declared with the SDK requirement order so the app's witness tables
//    fit; iOS 16 cannot run custom animations, so Animation(custom) falls back to .default.
import SwiftUI
import UIKit

// MARK: - Spring

public struct CCSpring: Hashable, Sendable {
    var m: Double, k: Double, c: Double   // mass, stiffness, damping

    init(m: Double, k: Double, c: Double) { self.m = max(m, 1e-6); self.k = max(k, 1e-6); self.c = max(c, 0) }
    public init(duration: TimeInterval = 0.5, bounce: Double = 0.0) {
        let zeta = bounce >= 0 ? 1 - bounce : 1 / (1 + bounce)
        let w = 2 * Double.pi / max(duration, 1e-4)
        self.init(m: 1, k: w * w, c: 2 * zeta * w)
    }
    public init(response: Double, dampingRatio: Double) {
        let w = 2 * Double.pi / max(response, 1e-4)
        self.init(m: 1, k: w * w, c: 2 * dampingRatio * w)
    }
    public init(mass: Double = 1.0, stiffness: Double, damping: Double, allowOverDamping: Bool = false) {
        var d = damping
        if !allowOverDamping { d = min(d, 2 * (stiffness * mass).squareRoot()) }
        self.init(m: mass, k: stiffness, c: d)
    }
    public init(settlingDuration: TimeInterval, dampingRatio: Double, epsilon: Double = 0.001) {
        let z = max(min(dampingRatio, 1), 0.01)
        let w0 = -log(max(epsilon, 1e-9)) / (z * max(settlingDuration, 1e-4))
        self.init(m: 1, k: w0 * w0, c: 2 * dampingRatio * w0)
    }

    var w0: Double { (k / m).squareRoot() }
    var zeta: Double { c / (2 * (k * m).squareRoot()) }

    public var duration: TimeInterval { 2 * Double.pi / w0 }
    public var bounce: Double { let z = zeta; return z <= 1 ? 1 - z : 1 / z - 1 }
    public var response: Double { duration }
    public var dampingRatio: Double { zeta }
    public var mass: Double { m }
    public var stiffness: Double { k }
    public var damping: Double { c }
    public var settlingDuration: TimeInterval { -log(0.001) / (max(min(zeta, 1), 0.01) * w0) }

    // displacement y(t) = A(t) * y0 + B(t) * v0 of the free oscillator
    func coeffs(_ t: Double) -> (Double, Double) {
        let w = w0, z = zeta
        if z < 0.999 {
            let wd = w * (1 - z * z).squareRoot(), e = exp(-z * w * t)
            return (e * (cos(wd * t) + z * w / wd * sin(wd * t)), e * sin(wd * t) / wd)
        } else if z <= 1.001 {
            let e = exp(-w * t)
            return (e * (1 + w * t), t * e)
        } else {
            let s = w * (z * z - 1).squareRoot()
            let r1 = -z * w + s, r2 = -z * w - s
            let e1 = exp(r1 * t), e2 = exp(r2 * t)
            return ((-r2 * e1 + r1 * e2) / (r1 - r2), (e1 - e2) / (r1 - r2))
        }
    }
    func scalarValue(_ t: Double) -> (Double, Double) {   // (fraction of target reached, weight of v0)
        let (a, b) = coeffs(max(t, 0)); return (1 - a, b)
    }

    public func settlingDuration<V>(target: V, initialVelocity: V = .zero, epsilon: Double) -> TimeInterval where V: VectorArithmetic {
        let mag = max(target.magnitudeSquared.squareRoot(), initialVelocity.magnitudeSquared.squareRoot() / max(w0, 1e-6), 1e-9)
        return -log(max(epsilon / mag, 1e-12)) / (max(min(zeta, 1), 0.01) * w0)
    }
    public func value<V>(target: V, initialVelocity: V = .zero, time: TimeInterval) -> V where V: VectorArithmetic {
        let (f, g) = scalarValue(time)
        return target.scaled(by: f) + initialVelocity.scaled(by: g)
    }
    public func velocity<V>(target: V, initialVelocity: V = .zero, time: TimeInterval) -> V where V: VectorArithmetic {
        let h = 1e-4
        let a = value(target: target, initialVelocity: initialVelocity, time: time + h)
        let b = value(target: target, initialVelocity: initialVelocity, time: max(time - h, 0))
        return (a - b).scaled(by: 1 / (time + h - max(time - h, 0)))
    }
    public func update<V>(value: inout V, velocity: inout V, target: V, deltaTime: TimeInterval) where V: VectorArithmetic {
        guard deltaTime.isFinite, deltaTime > 0 else { return }
        if deltaTime > 10 { value = target; velocity = .zero; return }     // long gap: settled, do not loop
        let steps = max(1, Int((deltaTime / (1.0 / 240)).rounded(.up)))
        let dt = deltaTime / Double(steps)
        for _ in 0..<steps {
            let a = force(target: target, position: value, velocity: velocity).scaled(by: 1 / m)
            velocity += a.scaled(by: dt)
            value += velocity.scaled(by: dt)
        }
    }
    public func force<V>(target: V, position: V, velocity: V) -> V where V: VectorArithmetic {
        (target - position).scaled(by: k) - velocity.scaled(by: c)
    }

    public func settlingDuration<V>(fromValue: V, toValue: V, initialVelocity: V, epsilon: Double) -> TimeInterval where V: Animatable {
        settlingDuration(target: toValue.animatableData - fromValue.animatableData, initialVelocity: initialVelocity.animatableData, epsilon: epsilon)
    }
    public func value<V>(fromValue: V, toValue: V, initialVelocity: V, time: TimeInterval) -> V where V: Animatable {
        var r = fromValue
        r.animatableData = fromValue.animatableData + value(target: toValue.animatableData - fromValue.animatableData,
                                                            initialVelocity: initialVelocity.animatableData, time: time)
        return r
    }
    public func velocity<V>(fromValue: V, toValue: V, initialVelocity: V, time: TimeInterval) -> V where V: Animatable {
        var r = fromValue
        r.animatableData = velocity(target: toValue.animatableData - fromValue.animatableData,
                                    initialVelocity: initialVelocity.animatableData, time: time)
        return r
    }
    public func force<V>(fromValue: V, toValue: V, position: V, velocity: V) -> V where V: Animatable {
        var r = fromValue
        r.animatableData = force(target: toValue.animatableData - fromValue.animatableData,
                                 position: position.animatableData - fromValue.animatableData, velocity: velocity.animatableData)
        return r
    }
}

extension Animation {
    public static func spring(_ spring: CCSpring, blendDuration: TimeInterval = 0.0) -> Animation {
        .interpolatingSpring(mass: spring.m, stiffness: spring.k, damping: spring.c, initialVelocity: 0)
    }
    public static func interpolatingSpring(_ spring: CCSpring, initialVelocity: Double = 0.0) -> Animation {
        .interpolatingSpring(mass: spring.m, stiffness: spring.k, damping: spring.c, initialVelocity: initialVelocity)
    }
    // iOS 16 cannot drive a custom animation curve.
    public init<A: CCCustomAnimation>(_ base: A) { self = .default }
}

// MARK: - CustomAnimation

public protocol CCAnimationStateKey {
    associatedtype Value
    static var defaultValue: Self.Value { get }
}

public struct CCAnimationState<Value: VectorArithmetic> {
    var storage: [ObjectIdentifier: Any] = [:]
    public init() {}
    public subscript<K: CCAnimationStateKey>(key: K.Type) -> K.Value {
        get { storage[ObjectIdentifier(key)] as? K.Value ?? K.defaultValue }
        set { storage[ObjectIdentifier(key)] = newValue }
    }
}

public struct CCAnimationContext<Value: VectorArithmetic> {
    public var state: CCAnimationState<Value>
    public var isLogicallyComplete: Bool
    var env: EnvironmentValues
    public var environment: EnvironmentValues { env }
    public func withState<T: VectorArithmetic>(_ state: CCAnimationState<T>) -> CCAnimationContext<T> {
        CCAnimationContext<T>(state: state, isLogicallyComplete: isLogicallyComplete, env: env)
    }
}

@preconcurrency public protocol CCCustomAnimation: Hashable, Sendable {
    nonisolated func animate<V>(value: V, time: TimeInterval, context: inout CCAnimationContext<V>) -> V? where V: VectorArithmetic
    nonisolated func velocity<V>(value: V, time: TimeInterval, context: CCAnimationContext<V>) -> V? where V: VectorArithmetic
    nonisolated func shouldMerge<V>(previous: Animation, value: V, time: TimeInterval, context: inout CCAnimationContext<V>) -> Bool where V: VectorArithmetic
}
extension CCCustomAnimation {
    public func velocity<V>(value: V, time: TimeInterval, context: CCAnimationContext<V>) -> V? where V: VectorArithmetic { nil }
    public func shouldMerge<V>(previous: Animation, value: V, time: TimeInterval, context: inout CCAnimationContext<V>) -> Bool where V: VectorArithmetic { false }
}

// MARK: - Transaction

public protocol CCTransactionKey {
    associatedtype Value
    static var defaultValue: Self.Value { get }
    static func _valuesEqual(_ lhs: Self.Value, _ rhs: Self.Value) -> Bool
}
extension CCTransactionKey {
    public static func _valuesEqual(_ lhs: Self.Value, _ rhs: Self.Value) -> Bool { false }
}
extension CCTransactionKey where Self.Value: Equatable {
    public static func _valuesEqual(_ lhs: Self.Value, _ rhs: Self.Value) -> Bool { lhs == rhs }
}

public struct CCAnimationCompletionCriteria: Hashable, Sendable {
    let kind: Int
    public static let logicallyComplete = CCAnimationCompletionCriteria(kind: 0)
    public static let removed = CCAnimationCompletionCriteria(kind: 1)
}

// Transaction cannot carry extra values on iOS 16: custom keys read back as their default.
extension SwiftUI.Transaction {
    public subscript<K: CCTransactionKey>(key: K.Type) -> K.Value {
        get { K.defaultValue }
        set {}
    }
    public mutating func addAnimationCompletion(criteria: CCAnimationCompletionCriteria = .logicallyComplete, _ completion: @escaping () -> Void) {
        ccRunAfterAnimation(animation, completion)
    }
}

// iOS 16 has no completion callbacks: run it once a typical animation has finished.
func ccRunAfterAnimation(_ animation: Animation?, _ completion: @escaping () -> Void) {
    let delay = animation == nil ? 0 : 0.4
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { completion() }
}

public func withAnimation<Result>(_ animation: Animation? = .default, completionCriteria: CCAnimationCompletionCriteria = .logicallyComplete,
                                  _ body: () throws -> Result, completion: @escaping () -> Void) rethrows -> Result {
    let r = try SwiftUI.withAnimation(animation, body)
    ccRunAfterAnimation(animation, completion)
    return r
}

extension UIView {
    @MainActor @preconcurrency public static func animate(_ animation: Animation, changes: () -> Void, completion: (() -> Void)? = nil) {
        withoutActuallyEscaping(changes) { ch in
            UIView.animate(withDuration: 0.35, delay: 0, options: [.curveEaseInOut, .allowUserInteraction], animations: ch) { _ in completion?() }
        }
    }
}

extension UIViewRepresentableContext {
    @MainActor @preconcurrency public func animate(changes: () -> Void, completion: (() -> Void)? = nil) {
        if transaction.animation != nil && !transaction.disablesAnimations {
            UIView.animate(.default, changes: changes, completion: completion)
        } else { changes(); completion?() }
    }
}
extension UIViewControllerRepresentableContext {
    @MainActor @preconcurrency public func animate(changes: () -> Void, completion: (() -> Void)? = nil) {
        if transaction.animation != nil && !transaction.disablesAnimations {
            UIView.animate(.default, changes: changes, completion: completion)
        } else { changes(); completion?() }
    }
}

// MARK: - Transition

public struct CCPlaceholderContentView<Value>: View {
    let content: AnyView
    public var body: some View { content }
}

@frozen public enum CCTransitionPhase: Hashable {
    case willAppear
    case identity
    case didDisappear
    public var isIdentity: Bool { self == .identity }
    public var value: Double {
        switch self { case .willAppear: return -1; case .identity: return 0; case .didDisappear: return 1 }
    }
}

public struct CCTransitionProperties: Sendable {
    public init(hasMotion: Bool = true) { self.hasMotion = hasMotion }
    public var hasMotion: Bool
}

public struct CC_Transition_ContentTransition {}

@preconcurrency @MainActor public protocol CCTransition {
    associatedtype Body: View
    @ViewBuilder @MainActor @preconcurrency func body(content: Self.Content, phase: CCTransitionPhase) -> Self.Body
    @MainActor @preconcurrency static var properties: CCTransitionProperties { get }
    typealias Content = CCPlaceholderContentView<Self>
    @MainActor @preconcurrency func _makeContentTransition(transition: inout CC_Transition_ContentTransition)
}

extension CCTransition {
    @MainActor @preconcurrency public static var properties: CCTransitionProperties { CCTransitionProperties() }
    @MainActor @preconcurrency public func _makeContentTransition(transition: inout CC_Transition_ContentTransition) {}
    @MainActor @preconcurrency public func apply<V: View>(content: V, phase: CCTransitionPhase) -> some View {
        body(content: CCPlaceholderContentView(content: AnyView(content)), phase: phase)
    }
    @MainActor @preconcurrency public func animation(_ animation: Animation?) -> some CCTransition {
        CCAnimatedTransition(base: self, anim: animation)
    }
    @MainActor @preconcurrency public func combined<T: CCTransition>(with other: T) -> some CCTransition {
        CCCombinedTransition(first: self, second: other)
    }
}

// Transitions that iOS 16 can express natively.
@MainActor protocol CCNativeTransition { var ccAny: AnyTransition { get } }

struct CCTransitionPhaseModifier<T: CCTransition>: ViewModifier {
    let t: T; let phase: CCTransitionPhase
    func body(content: Content) -> some View { t.apply(content: content, phase: phase) }
}

@MainActor func ccAnyTransition<T: CCTransition>(_ t: T) -> AnyTransition {
    if let n = t as? CCNativeTransition { return n.ccAny }
    return .asymmetric(
        insertion: .modifier(active: CCTransitionPhaseModifier(t: t, phase: .willAppear), identity: CCTransitionPhaseModifier(t: t, phase: .identity)),
        removal: .modifier(active: CCTransitionPhaseModifier(t: t, phase: .didDisappear), identity: CCTransitionPhaseModifier(t: t, phase: .identity)))
}

extension AnyTransition {
    public init<T: CCTransition>(_ transition: T) {
        self = MainActor.assumeIsolated { ccAnyTransition(transition) }
    }
}

extension View {
    public func transition<T: CCTransition>(_ t: T) -> some View {
        transition(AnyTransition(t))
    }
}

@preconcurrency @MainActor struct CCAnimatedTransition<Base: CCTransition>: CCTransition, CCNativeTransition {
    let base: Base; let anim: Animation?
    func body(content: Content, phase: CCTransitionPhase) -> some View {
        base.apply(content: content, phase: phase)
    }
    var ccAny: AnyTransition { ccAnyTransition(base).animation(anim) }
}

@preconcurrency @MainActor struct CCCombinedTransition<A: CCTransition, B: CCTransition>: CCTransition, CCNativeTransition {
    let first: A; let second: B
    func body(content: Content, phase: CCTransitionPhase) -> some View {
        second.apply(content: first.apply(content: content, phase: phase), phase: phase)
    }
    var ccAny: AnyTransition { ccAnyTransition(first).combined(with: ccAnyTransition(second)) }
}

@preconcurrency @MainActor public struct CCIdentityTransition: CCTransition, CCNativeTransition {
    public init() {}
    public func body(content: Content, phase: CCTransitionPhase) -> Content { content }
    public static let properties = CCTransitionProperties(hasMotion: false)
    var ccAny: AnyTransition { .identity }
}

@preconcurrency @MainActor public struct CCOpacityTransition: CCTransition, CCNativeTransition {
    public init() {}
    public func body(content: Content, phase: CCTransitionPhase) -> some View { content.opacity(phase.isIdentity ? 1 : 0) }
    public static let properties = CCTransitionProperties(hasMotion: false)
    var ccAny: AnyTransition { .opacity }
}

@preconcurrency @MainActor public struct CCOffsetTransition: CCTransition, CCNativeTransition {
    public var offset: CGSize
    public init(_ offset: CGSize) { self.offset = offset }
    public func body(content: Content, phase: CCTransitionPhase) -> some View { content.offset(phase.isIdentity ? .zero : offset) }
    var ccAny: AnyTransition { .offset(offset) }
}

func ccEdgeOffset(_ e: Edge, _ d: CGFloat = 1000) -> CGSize {
    switch e {
    case .top: return CGSize(width: 0, height: -d)
    case .bottom: return CGSize(width: 0, height: d)
    case .leading: return CGSize(width: -d, height: 0)
    case .trailing: return CGSize(width: d, height: 0)
    }
}
func ccOpposite(_ e: Edge) -> Edge {
    switch e { case .top: return .bottom; case .bottom: return .top; case .leading: return .trailing; case .trailing: return .leading }
}

@preconcurrency @MainActor public struct CCMoveTransition: CCTransition, CCNativeTransition {
    public var edge: Edge
    public init(edge: Edge) { self.edge = edge }
    public func body(content: Content, phase: CCTransitionPhase) -> some View { content.offset(phase.isIdentity ? .zero : ccEdgeOffset(edge)) }
    var ccAny: AnyTransition { .move(edge: edge) }
}

@preconcurrency @MainActor public struct CCPushTransition: CCTransition, CCNativeTransition {
    public var edge: Edge
    public init(edge: Edge) { self.edge = edge }
    public func body(content: Content, phase: CCTransitionPhase) -> some View {
        content
            .offset(phase == .willAppear ? ccEdgeOffset(edge) : phase == .didDisappear ? ccEdgeOffset(ccOpposite(edge)) : .zero)
            .opacity(phase.isIdentity ? 1 : 0)
    }
    var ccAny: AnyTransition { .push(from: edge) }
}

@preconcurrency @MainActor public struct CCScaleTransition: CCTransition, CCNativeTransition {
    public var scale: Double
    public var anchor: UnitPoint
    public init(_ scale: Double, anchor: UnitPoint = .center) { self.scale = scale; self.anchor = anchor }
    public func body(content: Content, phase: CCTransitionPhase) -> some View {
        content.scaleEffect(phase.isIdentity ? 1 : scale, anchor: anchor)
    }
    var ccAny: AnyTransition { .scale(scale: scale, anchor: anchor) }
}

@preconcurrency @MainActor public struct CCBlurReplaceTransition: CCTransition {
    public struct Configuration: Equatable {
        let up: Bool
        public static let downUp = Configuration(up: false)
        public static let upUp = Configuration(up: true)
    }
    public var configuration: Configuration
    public init(configuration: Configuration) { self.configuration = configuration }
    public func body(content: Content, phase: CCTransitionPhase) -> some View {
        content
            .blur(radius: phase.isIdentity ? 0 : 8)
            .scaleEffect(phase.isIdentity ? 1 : (phase == .willAppear && !configuration.up ? 0.8 : 1.15))
            .opacity(phase.isIdentity ? 1 : 0)
    }
}

@preconcurrency @MainActor public struct CCAsymmetricTransition<Insertion: CCTransition, Removal: CCTransition>: CCTransition, CCNativeTransition {
    public var insertion: Insertion
    public var removal: Removal
    public init(insertion: Insertion, removal: Removal) { self.insertion = insertion; self.removal = removal }
    @ViewBuilder public func body(content: Content, phase: CCTransitionPhase) -> some View {
        if phase == .didDisappear { removal.apply(content: content, phase: phase) }
        else { insertion.apply(content: content, phase: phase) }
    }
    public static var properties: CCTransitionProperties {
        CCTransitionProperties(hasMotion: Insertion.properties.hasMotion || Removal.properties.hasMotion)
    }
    var ccAny: AnyTransition { .asymmetric(insertion: ccAnyTransition(insertion), removal: ccAnyTransition(removal)) }
}

// MARK: - View modifiers that hand the content to a closure (iOS 17)

extension View {
    public func animation<V: View>(_ animation: Animation?, @ViewBuilder body: (CCPlaceholderContentView<Self>) -> V) -> some View {
        body(CCPlaceholderContentView(content: AnyView(self)))
            .transaction { t in if t.animation != nil { t.animation = animation } }
    }
    public func transaction<V: View>(_ transform: @escaping (inout SwiftUI.Transaction) -> Void,
                                     @ViewBuilder body: (CCPlaceholderContentView<Self>) -> V) -> some View {
        body(CCPlaceholderContentView(content: AnyView(self))).transaction(transform)
    }
    @ViewBuilder public func accessibilityLabel<V: View>(@ViewBuilder content: (_ label: CCPlaceholderContentView<Self>) -> V) -> some View {
        // Only a plain Text result can be passed to the native label modifier.
        if V.self == Text.self,
           let text = content(CCPlaceholderContentView(content: AnyView(self))) as? Text {
            accessibilityLabel(text)
        } else {
            self
        }
    }
}

// MARK: - Small iOS 17 effect types

@frozen @MainActor @preconcurrency public struct CC_GeometryGroupEffect: ViewModifier, Equatable {
    nonisolated public init() {}
    nonisolated public static func == (a: CC_GeometryGroupEffect, b: CC_GeometryGroupEffect) -> Bool { true }
    public func body(content: Content) -> some View { content }
}

public enum CCLayoutDirectionBehavior: Hashable, Sendable {
    case fixed
    case mirrors(in: LayoutDirection)
    public static var mirrors: CCLayoutDirectionBehavior { .mirrors(in: .rightToLeft) }
}

@frozen public struct CC_LayoutDirectionBehaviorEffect: ViewModifier {
    public var behavior: CCLayoutDirectionBehavior
    @inlinable public init(behavior: CCLayoutDirectionBehavior) { self.behavior = behavior }
    public func body(content: Content) -> some View {
        content.modifier(CCLayoutDirectionApply(behavior: behavior))
    }
}
struct CCLayoutDirectionApply: ViewModifier {
    let behavior: CCLayoutDirectionBehavior
    @Environment(\.layoutDirection) var dir
    func body(content: Content) -> some View {
        if case .mirrors(let d) = behavior { content.flipsForRightToLeftLayoutDirection(dir == d && d == .rightToLeft) }
        else { content }
    }
}

extension Shape {
    public var layoutDirectionBehavior: CCLayoutDirectionBehavior { .fixed }
}

extension Path {
    public func union(_ other: Path, eoFill: Bool = false) -> Path {
        Path(cgPath.union(other.cgPath, using: eoFill ? .evenOdd : .winding))
    }
    public func intersection(_ other: Path, eoFill: Bool = false) -> Path {
        Path(cgPath.intersection(other.cgPath, using: eoFill ? .evenOdd : .winding))
    }
}

extension ContentShapeKinds {
    public static var accessibility: ContentShapeKinds { .interaction }
}

extension ContentTransition {
    public static func numericText(value: Double) -> ContentTransition { .numericText(countsDown: false) }
}

// MARK: - Color.Resolved (iOS 17, @frozen: same stored layout)

@frozen public struct CCColorResolved: Hashable {
    public var linearRed: Float
    public var linearGreen: Float
    public var linearBlue: Float
    public var opacity: Float

    static func lin(_ v: Float) -> Float { v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4) }
    static func enc(_ v: Float) -> Float { v <= 0.0031308 ? v * 12.92 : 1.055 * powf(v, 1 / 2.4) - 0.055 }
    public init(red: Float, green: Float, blue: Float, opacity: Float = 1) {
        linearRed = Self.lin(red); linearGreen = Self.lin(green); linearBlue = Self.lin(blue); self.opacity = opacity
    }
    init(linear r: Float, _ g: Float, _ b: Float, _ a: Float) { linearRed = r; linearGreen = g; linearBlue = b; opacity = a }
    public var red: Float { get { Self.enc(linearRed) } set { linearRed = Self.lin(newValue) } }
    public var green: Float { get { Self.enc(linearGreen) } set { linearGreen = Self.lin(newValue) } }
    public var blue: Float { get { Self.enc(linearBlue) } set { linearBlue = Self.lin(newValue) } }
    public var cgColor: CGColor {
        CGColor(srgbRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(opacity))
    }
}

// SwiftUI keeps its environment in the traits while it updates a view, and a color it made reads its value from there;
// without it, the light one: Claude also asks outside an update, and its chat turned white in dark mode. So the last traits
// that had it are kept, one for light and one for dark.
// Adapted from px86-dev/Encore-Lite shims/missing/swiftui/Styles.swift (EncoreEnvironmentTraits) at 45d16b3 (GPL-3.0).
private final class CCEnvironmentTraits: @unchecked Sendable {
    static let shared = CCEnvironmentTraits()
    private let lock = NSLock()
    private var seen: [UIUserInterfaceStyle: UITraitCollection] = [:]
    static var hasEnvironment: Bool {
        let traits = UITraitCollection.current, key = "_environmentWrapper"
        return traits.responds(to: NSSelectorFromString(key)) && traits.value(forKey: key) != nil
    }
    func current(for style: UIUserInterfaceStyle) -> UITraitCollection {
        let traits = UITraitCollection.current, key = "_environmentWrapper"
        lock.lock(); defer { lock.unlock() }
        guard traits.responds(to: NSSelectorFromString(key)) else { return traits }
        if traits.value(forKey: key) != nil { seen[style] = traits; return traits }
        return seen[style] ?? traits
    }
}

/// The color with these traits, for the kinds of Color that need no environment: a UIColor, a system color, and either of
/// them with an opacity. SwiftUI's own way back to a UIColor takes the light one whenever there is no environment.
func ccColorFromParts(_ value: Any, _ traits: UITraitCollection, depth: Int = 0) -> UIColor? {
    if let color = value as? UIColor { return color.resolvedColor(with: traits) }
    guard depth < 8 else { return nil }
    let parts = Mirror(reflecting: value)
    if parts.displayStyle == .enum, parts.children.isEmpty {
        let system: [String: UIColor] = ["primary": .label, "secondary": .secondaryLabel, "tertiary": .tertiaryLabel,
            "quaternary": .quaternaryLabel, "red": .systemRed, "orange": .systemOrange, "yellow": .systemYellow,
            "green": .systemGreen, "mint": .systemMint, "teal": .systemTeal, "cyan": .systemCyan, "blue": .systemBlue,
            "indigo": .systemIndigo, "purple": .systemPurple, "pink": .systemPink, "brown": .systemBrown, "gray": .systemGray]
        return system[String(describing: value)]?.resolvedColor(with: traits)
    }
    var inner: Any?, opacity: Double?
    for part in parts.children {
        switch part.label {
        case "provider", "base", "super": inner = part.value
        case "opacity": opacity = part.value as? Double ?? (part.value as? CGFloat).map(Double.init)
        default: return nil                         // something else: leave it to SwiftUI
        }
    }
    if inner == nil, let above = parts.superclassMirror?.children.first(where: { $0.label == "base" }) { inner = above.value }
    guard let inner, let color = ccColorFromParts(inner, traits, depth: depth + 1) else { return nil }
    guard let opacity else { return color }
    return color.withAlphaComponent(color.cgColor.alpha * CGFloat(opacity))
}

extension Color {
    public init(_ resolved: CCColorResolved) {
        self.init(.sRGBLinear, red: Double(resolved.linearRed), green: Double(resolved.linearGreen),
                  blue: Double(resolved.linearBlue), opacity: Double(resolved.opacity))
    }
    public func resolve(in environment: EnvironmentValues) -> CCColorResolved {
        let style: UIUserInterfaceStyle = environment.colorScheme == .dark ? .dark : .light
        let traits = UITraitCollection(traitsFrom: [
            CCEnvironmentTraits.shared.current(for: style),
            UITraitCollection(userInterfaceStyle: style),
            UITraitCollection(accessibilityContrast: environment.colorSchemeContrast == .increased ? .high : .normal)])
        let ui = (CCEnvironmentTraits.hasEnvironment ? nil : ccColorFromParts(self, traits))
            ?? UIColor(self).resolvedColor(with: traits)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if !ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            var w: CGFloat = 0
            if ui.getWhite(&w, alpha: &a) { r = w; g = w; b = w }
        }
        return CCColorResolved(red: Float(r), green: Float(g), blue: Float(b), opacity: Float(a))
    }
}

extension Text {
    // iOS 16 Text only takes a Color. Map the common styles, take the color a composed style holds, drop the rest.
    public func foregroundStyle<S: ShapeStyle>(_ style: S) -> Text {
        if let c = style as? Color { return foregroundColor(c) }
        if style is HierarchicalShapeStyle {
            let level = Mirror(reflecting: style).children.first.flatMap { $0.value as? Int } ?? 0
            let colors: [Color] = [.primary, .secondary, Color(uiColor: .tertiaryLabel), Color(uiColor: .quaternaryLabel)]
            return foregroundColor(colors[max(0, min(level, colors.count - 1))])
        }
        if style is CCPlaceholderTextShapeStyle { return foregroundColor(Color(uiColor: .placeholderText)) }
        if style is CCLinkShapeStyle { return foregroundColor(.accentColor) }
        for child in Mirror(reflecting: style).children {
            if let c = child.value as? Color { return foregroundColor(c) }
        }
        return self
    }
}
