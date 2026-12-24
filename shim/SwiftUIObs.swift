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
#if CC_LEGACY_LAZY
// Keep the app's inlined tuple representation during the launch comparison.
// The non-ABI cache is only used during DynamicProperty.update().
private let ccCurWeakFn: (@convention(c) () -> UInt64)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_current_weak")
    .map { unsafeBitCast($0, to: (@convention(c) () -> UInt64).self) }
private let ccInvalWeakFn: (@convention(c) (UInt64) -> Void)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_invalidate_weak")
    .map { unsafeBitCast($0, to: (@convention(c) (UInt64) -> Void).self) }

final class CCLazyStateBox<Value> {
    var value: Value
    let owner: UInt64
    init(_ v: Value, owner: UInt64) { value = v; self.owner = owner }
}

enum CCLazyStateStore {
    struct Key: Hashable { let attr: UInt64; let addr: UInt }
    static var boxes: [Key: AnyObject] = [:]
    #if targetEnvironment(simulator)
    static var left = 24
    static func trace<V>(_ action: String, _ type: V.Type) {
        guard Thread.isMainThread, left > 0 else { return }
        left -= 1
        fputs("[GPTCompat16][lazy] legacy \(action) type=\(V.self) size=\(MemoryLayout<CCLazyState<V>>.size)\n", stderr)
    }
    #endif
}

@propertyWrapper
public struct CCLazyState<Value>: DynamicProperty {
    public enum Storage {
        case value(Value)
        case initially(() -> Value)
    }
    var storage: Storage
    var location: AnyObject?

    public init(wrappedValue: @autoclosure @escaping () -> Value) {
        storage = .initially(wrappedValue)
        location = nil
        #if targetEnvironment(simulator)
        CCLazyStateStore.trace("init", Value.self)
        #endif
    }

    private var initialValue: Value {
        switch storage {
        case .value(let v): return v
        case .initially(let f): return f()
        }
    }

    public mutating func update() {
        #if targetEnvironment(simulator)
        CCLazyStateStore.trace("update", Value.self)
        #endif
        if location is CCLazyStateBox<Value> { return }
        let attr = ccCurWeakFn?() ?? 0
        let addr = withUnsafeMutablePointer(to: &self) { UInt(bitPattern: $0) }
        let key = CCLazyStateStore.Key(attr: attr & 0xffff_ffff, addr: addr)
        if let b = CCLazyStateStore.boxes[key] as? CCLazyStateBox<Value> { location = b; return }
        let b = CCLazyStateBox(initialValue, owner: attr)
        CCLazyStateStore.boxes[key] = b
        location = b
    }

    public var wrappedValue: Value {
        get {
            #if targetEnvironment(simulator)
            CCLazyStateStore.trace("get", Value.self)
            #endif
            if let b = location as? CCLazyStateBox<Value> { return b.value }
            return initialValue
        }
        nonmutating set {
            guard let b = location as? CCLazyStateBox<Value> else { return }
            b.value = newValue
            ccInvalWeakFn?(b.owner)
        }
    }

    public var projectedValue: Binding<Value> {
        Binding(get: { self.wrappedValue }, set: { self.wrappedValue = $0 })
    }
}

#else
// The app inlines initialization and copies (Storage, AnyObject?). Leave
// both stored fields in that order. Register only the location word with
// SwiftUI, as State<Void>, whose zero-size value means _location alone
// occupies one pointer on iOS 16. State owns its lifetime per view field.
import ObjectiveC
private let ccLazyEvent: (@convention(c) (UInt, Int32) -> Void)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_lazy_event")
    .map { unsafeBitCast($0, to: (@convention(c) (UInt, Int32) -> Void).self) }
private enum CCLazyEvent: Int32 { case read = 0, write = 1, release = 2 }

private var ccLazyBoxKey: UInt8 = 0
private final class CCLazyStateBox<Value> {
    private let lock = NSLock()
    private var storage: Value
    init(_ value: Value) { storage = value }
    deinit { send(.release) }
    private func send(_ event: CCLazyEvent) {
        ccLazyEvent?(UInt(bitPattern: ObjectIdentifier(self)), event.rawValue)
    }
    var value: Value {
        get {
            send(.read)
            lock.lock(); defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            let previous = storage
            storage = newValue
            lock.unlock()
            withExtendedLifetime(previous) { send(.write) }
        }
    }
}

@propertyWrapper
public struct CCLazyState<Value>: DynamicProperty {
    public enum Storage {
        case value(Value)
        case initially(() -> Value)
    }
    var storage: Storage
    var location: AnyObject?

    public init(wrappedValue: @autoclosure @escaping () -> Value) {
        storage = .initially(wrappedValue)
        location = nil
    }

    public static func _makeProperty<V>(in buffer: inout _DynamicPropertyBuffer, container: _GraphValue<V>,
                                        fieldOffset: Int, inputs: inout _GraphInputs) {
        guard MemoryLayout<State<Void>>.size == MemoryLayout<AnyObject?>.size,
              MemoryLayout<State<Void>>.alignment == MemoryLayout<AnyObject?>.alignment,
              let offset = MemoryLayout<Self>.offset(of: \.location) else { return }
        State<Void>._makeProperty(in: &buffer, container: container, fieldOffset: fieldOffset + offset, inputs: &inputs)
    }

    // Only SwiftUI may populate the location word. In particular, a manual
    // update() before mounting must not put a foreign object into State.
    public mutating func update() {}
    private var initialValue: Value {
        switch storage {
        case .value(let value): return value
        case .initially(let make): return make()
        }
    }

    private func box() -> CCLazyStateBox<Value>? {
        guard let token = location else { return nil }
        objc_sync_enter(token)
        defer { objc_sync_exit(token) }
        if let current = objc_getAssociatedObject(token, &ccLazyBoxKey) as? CCLazyStateBox<Value> { return current }
        let created = CCLazyStateBox(initialValue)
        objc_setAssociatedObject(token, &ccLazyBoxKey, created, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return created
    }

    public var wrappedValue: Value {
        get {
            if let current = box() { return current.value }
            return initialValue
        }
        nonmutating set { box()?.value = newValue }
    }
    public var projectedValue: Binding<Value> {
        guard let current = box() else { return .constant(initialValue) }
        return Binding(get: { current.value }, set: { current.value = $0 })
    }
}

#endif
