// iOS 17 SwiftUI ⟷ Observation glue: Bindable, Environment(Observable.Type), View.environment(_: Observable?).
// Declared @available(iOS 17) only so the SDK's Observation module type-checks; the build rewrites the
// /usr/lib/swift/libswiftObservation.dylib load to @rpath (our own copy), so it all runs on iOS 16.
// NOTE: iOS 16 SwiftUI does not track @Observable reads — views won't refresh on change (stage 2).
import SwiftUI
import Observation

// MARK: - Bindable  (aliased: SwiftUI.Bindable -> GPTCompat16.CCBindable)

@available(iOS 17, *)
@dynamicMemberLookup   // (@propertyWrapper is compile-time only; omitted to avoid the memberwise-init access rule)
public struct CCBindable<Value> {
    public var wrappedValue: Value
    public var projectedValue: CCBindable<Value> { self }
}

@available(iOS 17, *)
extension CCBindable where Value: AnyObject {
    public subscript<Subject>(dynamicMember keyPath: ReferenceWritableKeyPath<Value, Subject>) -> Binding<Subject> {
        let object = wrappedValue
        return Binding(get: { object[keyPath: keyPath] }, set: { object[keyPath: keyPath] = $0 })
    }
}

@available(iOS 17, *)
extension CCBindable where Value: AnyObject, Value: Observable {
    public init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    public init(_ wrappedValue: Value) { self.wrappedValue = wrappedValue }
    public init(projectedValue: CCBindable<Value>) { self = projectedValue }
}

@available(iOS 17, *)
extension CCBindable: Identifiable where Value: Identifiable {
    public var id: Value.ID { wrappedValue.id }
}

@available(iOS 17, *)
extension CCBindable: @unchecked Sendable where Value: Sendable {}

// MARK: - Observable objects in the environment, keyed by type

public struct CCObsKey<T: AnyObject>: Hashable {
    public init() {}
}

struct CCObsStoreKey: EnvironmentKey {
    static let defaultValue: [ObjectIdentifier: AnyObject] = [:]
}

extension EnvironmentValues {
    var ccObsStore: [ObjectIdentifier: AnyObject] {
        get { self[CCObsStoreKey.self] }
        set { self[CCObsStoreKey.self] = newValue }
    }

    public subscript<T: AnyObject>(ccObs key: CCObsKey<T>) -> T {
        guard let o = ccObsStore[ObjectIdentifier(T.self)] as? T else {
            fatalError("No Observable object of type \(T.self) found. A View.environment(_:) for \(T.self) may be missing as an ancestor of this view.")
        }
        return o
    }

    public subscript<T: AnyObject>(ccObsOptional key: CCObsKey<T>) -> T? {
        ccObsStore[ObjectIdentifier(T.self)] as? T
    }
}

@available(iOS 17, *)
extension Environment {
    /// Environment.init<A: AnyObject & Observable>(A.Type) -> Environment<A>
    public init(_ objectType: Value.Type) where Value: AnyObject, Value: Observable {
        self.init(\EnvironmentValues.[ccObs: CCObsKey<Value>()])
    }

    /// Environment.init<A, B: AnyObject & Observable>(B.Type) -> Environment<B?> where A == B?
    public init<T>(_ objectType: T.Type) where Value == T?, T: AnyObject, T: Observable {
        self.init(\EnvironmentValues.[ccObsOptional: CCObsKey<T>()])
    }
}

@available(iOS 17, *)
extension View {
    /// View.environment<A: AnyObject & Observable>(A?) -> some View
    public func environment<T: AnyObject & Observable>(_ object: T?) -> some View {
        transformEnvironment(\.ccObsStore) { $0[ObjectIdentifier(T.self)] = object }
    }
}

// MARK: - simple EnvironmentValues back-fills

struct CCAppearsActiveKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// iOS 17 EnvironmentValues.appearsActive (iOS: window is foreground-active; approximated as true)
    public var appearsActive: Bool {
        get { self[CCAppearsActiveKey.self] }
        set { self[CCAppearsActiveKey.self] = newValue }
    }

    /// iOS 17 EnvironmentValues.accessibilityPlayAnimatedImages
    public var accessibilityPlayAnimatedImages: Bool { !UIAccessibility.isReduceMotionEnabled }
}

// MARK: - SwiftUI.LazyState (iOS 18, SPI)  (aliased: SwiftUI.LazyState -> GPTCompat16.CCLazyState)
// `@LazyState var model = Model()`: the initial value is created once, on first read, and kept like @State.
final class CCLazyStateBox<Value> {
    var value: Value?
    init() {}
}

@propertyWrapper
public struct CCLazyState<Value>: DynamicProperty {
    public enum Storage {
        case value(Value)
        case initially(() -> Value)
    }
    @State private var box = CCLazyStateBox<Value>()
    @State private var generation = 0
    private let make: () -> Value

    public init(wrappedValue: @autoclosure @escaping () -> Value) {
        make = wrappedValue
    }

    public var wrappedValue: Value {
        get {
            if let v = box.value { return v }
            let v = make()
            box.value = v
            return v
        }
        nonmutating set {
            box.value = newValue
            generation &+= 1
        }
    }

    public var projectedValue: Binding<Value> {
        Binding(get: { self.wrappedValue }, set: { self.wrappedValue = $0 })
    }
}
