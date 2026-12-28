// Swift 6 (iOS 18) `isolation:` variants of concurrency APIs. On iOS 18 they are @backDeployed, but an
// iOS 18 deployment target calls the new symbols directly. Implemented on top of the iOS 13+ entry points
// (`_unsafeInheritExecutor_*` = the old ABI names); the isolation argument is ignored.

// Generic helpers: in a generic context `it.next()` can only mean the old `next()` requirement.
@inline(never)
func ccNextNonThrowing<I: AsyncIteratorProtocol>(_ it: inout I) async -> I.Element? {
    do { return try await it.next() }
    catch { return nil }
}

@inline(never)
func ccNextThrowing<I: AsyncIteratorProtocol>(_ it: inout I) async throws -> I.Element? {
    try await it.next()
}

// MARK: - free functions

@_silgen_name("cc16_group_ended") func ccGroupEnded()       // TaskLocals16.c

public func withTaskGroup<ChildTaskResult: Sendable, GroupResult>(
    of childTaskResultType: ChildTaskResult.Type, returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?, body: (inout TaskGroup<ChildTaskResult>) async -> GroupResult) async -> GroupResult {
    defer { ccGroupEnded() }
    return await _unsafeInheritExecutor_withTaskGroup(of: childTaskResultType, returning: returnType, body: body)
}

public func withThrowingTaskGroup<ChildTaskResult: Sendable, GroupResult>(
    of childTaskResultType: ChildTaskResult.Type, returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout ThrowingTaskGroup<ChildTaskResult, any Error>) async throws -> GroupResult) async rethrows -> GroupResult {
    defer { ccGroupEnded() }
    return try await _unsafeInheritExecutor_withThrowingTaskGroup(of: childTaskResultType, returning: returnType, body: body)
}

public func withTaskCancellationHandler<T>(operation: () async throws -> T, onCancel handler: @Sendable () -> Void,
                                           isolation: isolated (any Actor)?) async rethrows -> T {
    try await _unsafeInheritExecutor_withTaskCancellationHandler(operation: operation, onCancel: handler)
}

extension TaskLocal {
    @discardableResult
    public final func withValue<R>(_ valueDuringOperation: Value, operation: () async throws -> R,
                                   isolation: isolated (any Actor)?, file: String, line: UInt) async rethrows -> R {
        if let result = try await cc16WithValue(valueDuringOperation, isolation: isolation, operation: operation) { return result }
        return try await _unsafeInheritExecutor_withValue(valueDuringOperation, operation: operation, file: file, line: line)
    }
}

// MARK: - next(isolation:)

extension TaskGroup {
    public mutating func next(isolation: isolated (any Actor)?) async -> ChildTaskResult? {
        var it = makeAsyncIterator()
        return await ccNextNonThrowing(&it)
    }

    public mutating func awaitAllRemainingTasks(isolation: isolated (any Actor)?) async {
        var it = makeAsyncIterator()
        while await ccNextNonThrowing(&it) != nil {}
    }
}

extension TaskGroup.Iterator {
    public mutating func next(isolation actor: isolated (any Actor)?) async -> TaskGroup<ChildTaskResult>.Iterator.Element? {
        await ccNextNonThrowing(&self)
    }
}

extension ThrowingTaskGroup {
    public mutating func next(isolation: isolated (any Actor)?) async throws -> ChildTaskResult? {
        var it = makeAsyncIterator()
        return try await ccNextThrowing(&it)
    }
}

extension ThrowingTaskGroup.Iterator {
    public mutating func next(isolation actor: isolated (any Actor)?) async throws(Failure)
        -> ThrowingTaskGroup<ChildTaskResult, Failure>.Iterator.Element? {
        do { return try await ccNextThrowing(&self) }
        catch {
            guard let failure = error as? Failure else { return nil }
            throw failure
        }
    }
}

extension AsyncStream.Iterator {
    public mutating func next(isolation actor: isolated (any Actor)?) async -> Element? {
        await ccNextNonThrowing(&self)
    }
}

extension AsyncThrowingStream.Iterator {
    public mutating func next(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        do { return try await ccNextThrowing(&self) }
        catch {
            guard let failure = error as? Failure else { return nil }
            throw failure
        }
    }
}

// MARK: - GlobalActor.assertIsolated (iOS 17)

extension GlobalActor {
    public static func assertIsolated(_ message: @autoclosure () -> String = String(),
                                      file: StaticString = #fileID, line: UInt = #line) {}
}

// ThrowingDiscardingTaskGroup (Swift 5.9 runtime, iOS 17). iOS 16 has no discarding groups: run the body on an
// ordinary throwing group (same single-pointer layout). The client's inlined
// addTask must still see the real runtime group in its first word.
@frozen public struct CCThrowingDiscardingTaskGroup<Failure: Error> {
    @usableFromInline var _group: UnsafeRawPointer
    public func cancelAll() { unsafeBitCast(self, to: ThrowingTaskGroup<Void, any Error>.self).cancelAll() }
}

// The group may be cancelled while the body is still submitting children.
// AsyncStream.next() would end on cancellation, letting next() observe an
// empty group between submissions. A continuation stays suspended until the
// body returns, even for a cancelled task. The actor also covers finish
// arriving before the initial wait.
private actor CCGroupGate {
    private var open = false
    private var waiting: CheckedContinuation<Void, Never>?
    func wait() async {
        guard !open else { return }
        await withCheckedContinuation { waiting = $0 }
    }
    func finish() {
        open = true
        waiting?.resume()
        waiting = nil
    }
}

// Only one consumer may call next(). The body owns task submission and runs
// on its original task. The consumer is always joined before group teardown.
private struct CCGroupDrain: @unchecked Sendable {
    let handle: CCThrowingDiscardingTaskGroup<any Error>
    func run() async -> (any Error)? {
        var group = unsafeBitCast(handle, to: ThrowingTaskGroup<Void, any Error>.self)
        var first: (any Error)?
        while true {
            do {
                guard let _ = try await group.next() else { return first }
            } catch {
                if first == nil {
                    first = error
                    group.cancelAll()
                }
            }
        }
    }
}

public func withThrowingDiscardingTaskGroup<GroupResult>(
    returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout CCThrowingDiscardingTaskGroup<any Error>) async throws -> GroupResult) async throws -> GroupResult {
    defer { ccGroupEnded() }
    return try await _unsafeInheritExecutor_withThrowingTaskGroup(of: Void.self, returning: returnType) { g in
        var d = unsafeBitCast(g, to: CCThrowingDiscardingTaskGroup<any Error>.self)
        let gate = CCGroupGate()
        g.addTask { await gate.wait() }
        let consumer = CCGroupDrain(handle: d)
        let drain = Task.detached { await consumer.run() }
        let result: GroupResult
        do { result = try await body(&d) }
        catch {
            g.cancelAll()
            await gate.finish()
            let childError = await drain.value
            if error is CancellationError, let childError { throw childError }
            throw error
        }
        await gate.finish()
        if let childError = await drain.value { throw childError }
        return result
    }
}

// DiscardingTaskGroup's SDK addTask is emitted into the client. Keep the same
// one-word group handle, and consume completed children even if the producer
// is long-lived. The gate prevents the only consumer from exiting between
// submissions or on early cancellation, as in the throwing variant above.
@frozen public struct CCDiscardingTaskGroup {
    @usableFromInline let _group: UnsafeRawPointer
    // Retain the c2 public ABI without storing a second pointer.
    @usableFromInline var handle: UnsafeRawPointer { _group }

    public func cancelAll() {
        unsafeBitCast(self, to: TaskGroup<Void>.self).cancelAll()
    }
}

private struct CCDiscardingDrain: @unchecked Sendable {
    let handle: CCDiscardingTaskGroup

    // Client-emitted addTaskUnlessCancelled checks the runtime group's
    // pending-task flag synchronously, before creating a child.
    func cancelAll() {
        unsafeBitCast(handle, to: TaskGroup<Void>.self).cancelAll()
    }

    func run() async {
        var group = unsafeBitCast(handle, to: TaskGroup<Void>.self)
        while await group.next() != nil {}
    }
}

public func withDiscardingTaskGroup<GroupResult>(
    returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout CCDiscardingTaskGroup) async -> GroupResult) async -> GroupResult {
    defer { ccGroupEnded() }
    return await _unsafeInheritExecutor_withTaskGroup(of: Void.self, returning: returnType) { g in
        var handle = unsafeBitCast(g, to: CCDiscardingTaskGroup.self)
        let gate = CCGroupGate()
        g.addTask { await gate.wait() }
        let consumer = CCDiscardingDrain(handle: handle)
        let drain = Task.detached { await consumer.run() }
        // Older runtimes can enter this callback while cancelling the owner.
        // Do not re-enter TaskGroup.cancelAll from that callback on 16.2/16.3.
        // Let structured cancellation reach the children, then join the drain
        // before the underlying group goes out of scope. A client using
        // addTaskUnlessCancelled may see an already cancelled child instead
        // of synchronous rejection on these runtimes.
        guard #available(iOS 16.4, *) else {
            let result = await body(&handle)
            await gate.finish()
            await drain.value
            return result
        }
        return await _unsafeInheritExecutor_withTaskCancellationHandler(operation: {
            let result = await body(&handle)
            await gate.finish()
            await drain.value
            return result
        }, onCancel: { consumer.cancelAll() })
    }
}
