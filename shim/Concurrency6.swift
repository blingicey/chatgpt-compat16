// Swift 6 (iOS 18) `isolation:` variants of concurrency APIs. On iOS 18 they are @backDeployed, but an
// iOS 18 deployment target calls the new symbols directly. Implemented on top of the iOS 13+ entry points
// (`_unsafeInheritExecutor_*` = the old ABI names); the isolation argument is ignored.

// Generic helpers: in a generic context `it.next()` can only mean the old `next()` requirement.
@inline(never)
func ccNextNonThrowing<I: AsyncIteratorProtocol>(_ it: inout I) async -> I.Element? {
    try! await it.next()
}

@inline(never)
func ccNextThrowing<I: AsyncIteratorProtocol>(_ it: inout I) async throws -> I.Element? {
    try await it.next()
}

// MARK: - free functions

public func withTaskGroup<ChildTaskResult: Sendable, GroupResult>(
    of childTaskResultType: ChildTaskResult.Type, returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?, body: (inout TaskGroup<ChildTaskResult>) async -> GroupResult) async -> GroupResult {
    await _unsafeInheritExecutor_withTaskGroup(of: childTaskResultType, returning: returnType, body: body)
}

public func withThrowingTaskGroup<ChildTaskResult: Sendable, GroupResult>(
    of childTaskResultType: ChildTaskResult.Type, returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout ThrowingTaskGroup<ChildTaskResult, any Error>) async throws -> GroupResult) async rethrows -> GroupResult {
    try await _unsafeInheritExecutor_withThrowingTaskGroup(of: childTaskResultType, returning: returnType, body: body)
}

public func withTaskCancellationHandler<T>(operation: () async throws -> T, onCancel handler: @Sendable () -> Void,
                                           isolation: isolated (any Actor)?) async rethrows -> T {
    try await _unsafeInheritExecutor_withTaskCancellationHandler(operation: operation, onCancel: handler)
}

extension TaskLocal {
    @discardableResult
    public final func withValue<R>(_ valueDuringOperation: Value, operation: () async throws -> R,
                                   isolation: isolated (any Actor)?, file: String, line: UInt) async rethrows -> R {
        try await _unsafeInheritExecutor_withValue(valueDuringOperation, operation: operation, file: file, line: line)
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
        do { return try await ccNextThrowing(&self) } catch { throw error as! Failure }
    }
}

extension AsyncStream.Iterator {
    public mutating func next(isolation actor: isolated (any Actor)?) async -> Element? {
        await ccNextNonThrowing(&self)
    }
}

extension AsyncThrowingStream.Iterator {
    public mutating func next(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        do { return try await ccNextThrowing(&self) } catch { throw error as! Failure }
    }
}

// MARK: - GlobalActor.assertIsolated (iOS 17)

extension GlobalActor {
    public static func assertIsolated(_ message: @autoclosure () -> String = String(),
                                      file: StaticString = #fileID, line: UInt = #line) {}
}

// ThrowingDiscardingTaskGroup (Swift 5.9 runtime, iOS 17). iOS 16 has no discarding groups: run the body on an
// ordinary throwing group (same single-pointer layout) and drain the child results before returning.
@frozen public struct CCThrowingDiscardingTaskGroup<Failure: Error> {
    @usableFromInline var _group: UnsafeRawPointer
    public func cancelAll() { unsafeBitCast(self, to: ThrowingTaskGroup<Void, any Error>.self).cancelAll() }
}

public func withThrowingDiscardingTaskGroup<GroupResult>(
    returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout CCThrowingDiscardingTaskGroup<any Error>) async throws -> GroupResult) async throws -> GroupResult {
    try await _unsafeInheritExecutor_withThrowingTaskGroup(of: Void.self, returning: returnType) { g in
        var d = unsafeBitCast(g, to: CCThrowingDiscardingTaskGroup<any Error>.self)
        let r = try await body(&d)
        while let _ = try await g.next() {}
        return r
    }
}
