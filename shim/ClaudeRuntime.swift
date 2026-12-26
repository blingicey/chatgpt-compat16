// Swift runtime additions for the iOS 18 client. The simulator exercises
// these bodies even when only the original app's alias list is built.

// lib_Swift.swiftinterface 17349...17424. Reuse the sorted, coalesced
// half-open ranges of G_RangeSet.swift. Do not iterate over individual values.
extension CCRangeSet {
    public var isEmpty: Bool { _ranges.isEmpty }

    public mutating func formUnion(_ other: __owned Self) {
        for range in other._ranges { _ranges._insert(contentsOf: range) }
    }

    public func isSubset(of other: Self) -> Bool {
        var j = 0
        for range in _ranges {
            while j < other._ranges.endIndex && other._ranges[j].upperBound <= range.lowerBound { j += 1 }
            guard j < other._ranges.endIndex, other._ranges[j].lowerBound <= range.lowerBound,
                  range.upperBound <= other._ranges[j].upperBound else { return false }
        }
        return true
    }

    public __consuming func subtracting(_ other: Self) -> Self {
        var result = Self()
        var j = 0
        for range in _ranges {
            var lo = range.lowerBound
            while j < other._ranges.endIndex && other._ranges[j].lowerBound < range.upperBound {
                let cut = other._ranges[j]
                if lo < cut.lowerBound { result._ranges._insert(contentsOf: lo..<cut.lowerBound) }
                lo = Swift.max(lo, cut.upperBound)
                if lo >= range.upperBound { break } // this cut may span the next range
                j += 1
            }
            if lo < range.upperBound { result._ranges._insert(contentsOf: lo..<range.upperBound) }
        }
        return result
    }
}

// lib__Concurrency.swiftinterface 4089. A single word used by the
// client's inlined DiscardingTaskGroup.addTask. iOS 16 accepts the
// submission but queues completed children until somebody takes them.
@frozen public struct CCDiscardingTaskGroup {
    @usableFromInline let handle: UnsafeRawPointer

    public func cancelAll() {
        unsafeBitCast(self, to: TaskGroup<Void>.self).cancelAll()
    }
}

// Keep one child pending while submissions are still possible. Otherwise
// the drainer could observe an empty group, even before the first addTask.
// A checked continuation remains pending when the parent is cancelled.
private actor CCDiscardGate {
    private var open = false
    private var continuation: CheckedContinuation<Void, Never>?
    func wait() async {
        guard !open else { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func finish() {
        open = true
        continuation?.resume()
        continuation = nil
    }
}

private struct CCDiscardDrain: @unchecked Sendable {
    let handle: CCDiscardingTaskGroup
    func run() async {
        var group = unsafeBitCast(handle, to: TaskGroup<Void>.self)
        while await group.next() != nil {}
    }
}

public func withDiscardingTaskGroup<Result>(
    returning returnType: Result.Type, isolation: isolated (any Actor)?,
    body: (inout CCDiscardingTaskGroup) async -> Result
) async -> Result {
    await _unsafeInheritExecutor_withTaskGroup(of: Void.self, returning: returnType) { group in
        let gate = CCDiscardGate()
        group.addTask { await gate.wait() }
        var handle = unsafeBitCast(group, to: CCDiscardingTaskGroup.self)
        let consumer = CCDiscardDrain(handle: handle)
        let drain = Task.detached { await consumer.run() }
        let result = await body(&handle)
        await gate.finish()
        await drain.value
        return result
    }
}

@available(iOS 18, *)
extension AsyncDropFirstSequence.Iterator {
    public mutating func g16_next(isolation actor: isolated (any Actor)?) async throws(Base.Failure) -> Base.Element? {
        do { return try await ccNextThrowing(&self) }
        catch {
            guard let failure = error as? Base.Failure else { return nil }
            throw failure
        }
    }
}

// The SDK fallback for Task.immediate on the main actor. As with a regular
// Task on 16, the first instruction may run after the caller returns.
extension Task where Failure == Never {
    @_silgen_name("$sScTss5NeverORs_rlE16startOnMainActor8priority_ScTyxABGScPSg_xyYaYbScMYccntFZ")
    public static func ccStartOnMainActor(
        priority: TaskPriority?, _ operation: __owned @escaping @MainActor @Sendable () async -> Success
    ) -> Task<Success, Never> {
        Task(priority: priority) { @MainActor in await operation() }
    }
}
extension Task where Failure == any Error {
    @_silgen_name("$sScTss5Error_pRs_rlE16startOnMainActor8priority_ScTyxsAA_pGScPSg_xyYaYbKScMYccntFZ")
    public static func ccStartOnMainActor(
        priority: TaskPriority?, _ operation: __owned @escaping @MainActor @Sendable () async throws -> Success
    ) -> Task<Success, any Error> {
        Task(priority: priority) { @MainActor in try await operation() }
    }
}

extension SerialExecutor {
    public func g16_asUnownedSerialExecutor() -> UnownedSerialExecutor {
        UnownedSerialExecutor(ordinary: self)
    }
}

// Match the requirement order of TaskExecutor, including its inherited
// Executor witness. No task-executor preference is installed on iOS 16.
// The default executor reference is the two-word generic executor (0, 0).
@frozen public struct CCUnownedTaskExecutor: Sendable {
    @usableFromInline let identity: UInt
    @usableFromInline let implementation: UInt
}
public protocol CCTaskExecutor: Executor {
    @_nonoverride func enqueue(_ job: UnownedJob)
    @available(iOS 17, *)
    @_nonoverride func enqueue(_ job: consuming Job)
    @available(iOS 17, *)
    @_nonoverride func enqueue(_ job: consuming ExecutorJob)
    func asUnownedTaskExecutor() -> CCUnownedTaskExecutor
}
extension CCTaskExecutor {
    public func asUnownedTaskExecutor() -> CCUnownedTaskExecutor {
        CCUnownedTaskExecutor(identity: 0, implementation: 0)
    }
}

@_silgen_name("swift_task_enqueueGlobal")
private func ccEnqueueGlobal(_ job: UnownedJob)

private final class CCGlobalTaskExecutor: CCTaskExecutor {
    static let shared = CCGlobalTaskExecutor()
    func enqueue(_ job: UnownedJob) { ccEnqueueGlobal(job) }
    @available(iOS 17, *)
    func enqueue(_ job: consuming Job) { ccEnqueueGlobal(UnownedJob(job)) }
    @available(iOS 17, *)
    func enqueue(_ job: consuming ExecutorJob) { ccEnqueueGlobal(UnownedJob(job)) }
}

@_silgen_name("$ss24globalConcurrentExecutorSch_pvg")
public func ccGlobalConcurrentExecutor() -> any CCTaskExecutor {
    CCGlobalTaskExecutor.shared
}

public func withTaskExecutorPreference<Result, Failure: Error>(
    _ executor: (any CCTaskExecutor)?, isolation: isolated (any Actor)?,
    operation: () async throws(Failure) -> Result
) async throws(Failure) -> Result {
    try await operation()
}

// Preserve the earlier unconstrained layout for AtomicLazyReference only.
// Its storage is an optional unmanaged pointer, independent of Atomic<Bool>.
@frozen public struct CCAtomic<Value> {
    @usableFromInline var representation: Value
}
@frozen public struct CCAtomicLazyReference<Instance: AnyObject> {
    @usableFromInline var storage: CCAtomic<Unmanaged<Instance>?>
}
public protocol CCAtomicRepresentable {
    associatedtype AtomicRepresentation
    static func encodeAtomicRepresentation(_ value: consuming Self) -> AtomicRepresentation
    static func decodeAtomicRepresentation(_ storage: consuming AtomicRepresentation) -> Self
}

// MAIN +0x16616cc reads both generic arguments of Atomic<Bool>. Its
// destructor resolves AtomicRepresentation and calls the decode witness.
// Keep the previous exports, but route the imported descriptor to this type.
@frozen public struct CCAtomicStorage<Value: CCAtomicRepresentable> {
    @usableFromInline var representation: Value.AtomicRepresentation
}
extension Bool: CCAtomicRepresentable {
    public typealias AtomicRepresentation = UInt8
    public static func encodeAtomicRepresentation(_ value: consuming Bool) -> UInt8 { value ? 1 : 0 }
    public static func decodeAtomicRepresentation(_ storage: consuming UInt8) -> Bool { storage != 0 }
}

// The only call in this client creates 512 different AnyKeyPath keys in
// a loop and uses them as opaque observation identifiers. Never read a byte
// at an arbitrary offset of a caller-provided root on older runtimes.
private struct CCObservationKeyRoot {
    subscript(root: ObjectIdentifier, value: ObjectIdentifier, offset: Int) -> Void { () }
}
@_silgen_name("$ss25_createOffsetBasedKeyPath4root5value6offsets03AnydE0CypXp_ypXpSitF")
public func ccOffsetKeyPath(root: Any.Type, value: Any.Type, offset: Int) -> AnyKeyPath {
    let r = ObjectIdentifier(root), v = ObjectIdentifier(value)
    return \CCObservationKeyRoot.[r, v, offset]
}

// The Decodable requirement passes the destination in x8 and decoder
// in x0. There is no possible value of Never, so always return an error.
@_silgen_name("cc_never_decode")
public func ccNeverDecode(_ decoder: any Decoder) throws {
    throw DecodingError.typeMismatch(Never.self, .init(codingPath: decoder.codingPath,
                                                      debugDescription: "Cannot decode a value of Never"))
}
