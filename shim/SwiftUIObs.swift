import Darwin
// iOS 17 SwiftUI ⟷ Observation glue: Bindable, Environment(Observable.Type), View.environment(_: Observable?).
// Declared @available(iOS 17) only so the SDK's Observation module type-checks; the build rewrites the
// /usr/lib/swift/libswiftObservation.dylib load to @rpath (our own copy), so it all runs on iOS 16.
// vendor/Observation/obs_support.c tracks reads from SwiftUI rules and queues refreshes.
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
// The app may construct this inline as (Storage, AnyObject?). iOS 16's
// frozen State<Storage> contains exactly those fields (_value, _location).
// Use the system DynamicProperty installation so the location belongs to
// this field of this view, even outside a body tracked by Observation.
// The simulator lazy test checks the old layout and inlined .value form.
private final class CCLazyInitial<Value> {
    private var storage: CCLazyState<Value>.Storage
    private let lock = NSLock()

    init(_ make: @escaping () -> Value) { storage = .initially(make) }
    func get() -> Value {
        lock.lock()
        defer { lock.unlock() }
        switch storage {
        case .value(let value): return value
        case .initially(let make):
            let value = make()
            storage = .value(value)      // also releases the original factory
            return value
        }
    }
}

@propertyWrapper
public struct CCLazyState<Value>: DynamicProperty {
    public enum Storage {
        case value(Value)
        case initially(() -> Value)
    }

    @State private var storage: Storage

    public init(wrappedValue: @autoclosure @escaping () -> Value) {
        let initial = CCLazyInitial(wrappedValue)
        _storage = State(initialValue: .initially(initial.get))
    }

    // SwiftUI installs and updates the nested State first. Keep this
    // explicit method for the existing direct update() symbol.
    public mutating func update() {}

    public var wrappedValue: Value {
        get {
            switch storage {
            case .value(let value): return value
            case .initially(let make): return make()
            }
        }
        nonmutating set { storage = .value(newValue) }
    }

    public var projectedValue: Binding<Value> {
        Binding(get: { self.wrappedValue }, set: { self.wrappedValue = $0 })
    }
}
