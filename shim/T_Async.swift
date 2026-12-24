#if targetEnvironment(simulator)
import Foundation

private enum CCChildError: Error { case sample }
private final class CCGroupEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var times = [String: UInt64]()
    func mark(_ key: String) {
        lock.lock()
        times[key] = DispatchTime.now().uptimeNanoseconds
        lock.unlock()
    }
    func seen(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return times[key] != nil
    }
    func delay(_ key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        guard let t = times["throw"], let end = times[key], end >= t else { return -1 }
        return Int((end - t) / 1_000_000)
    }
}

// Exercise the SDK's inlined submission path, including its discarding flag.
@available(iOS 17, *)
private func ccSubmit(_ d: inout CCThrowingDiscardingTaskGroup<any Error>,
                      _ operation: @escaping @Sendable () async throws -> Void) {
    var g = unsafeBitCast(d, to: ThrowingDiscardingTaskGroup<any Error>.self)
    g.addTask(operation: operation)
}

// The group retains a failed child's error until the result is removed.
private final class CCLateError: Error, @unchecked Sendable {
    let events: CCGroupEvents
    let id: Int
    init(_ events: CCGroupEvents, _ id: Int) {
        self.events = events
        self.id = id
        events.mark("created-\(id)")
    }
    deinit { events.mark("released-\(id)") }
}

// Simulator control using the pre-fix drain. Run exactly the same SDK
// submissions through both consumers, without a version switch on device.
private struct CCPreviousGroupDrain: @unchecked Sendable {
    let handle: CCThrowingDiscardingTaskGroup<any Error>
    func run() async -> (any Error)? {
        var group = unsafeBitCast(handle, to: ThrowingTaskGroup<Void, any Error>.self)
        do {
            while let _ = try await group.next() {}
            return nil
        } catch {
            group.cancelAll()
            return error
        }
    }
}

private func ccPreviousDiscardingGroup<GroupResult>(
    returning returnType: GroupResult.Type,
    isolation: isolated (any Actor)?,
    body: (inout CCThrowingDiscardingTaskGroup<any Error>) async throws -> GroupResult) async throws -> GroupResult {
    try await _unsafeInheritExecutor_withThrowingTaskGroup(of: Void.self, returning: returnType) { g in
        var d = unsafeBitCast(g, to: CCThrowingDiscardingTaskGroup<any Error>.self)
        var gate: AsyncStream<Void>.Continuation?
        let keepAlive = AsyncStream<Void> { gate = $0 }
        g.addTask {
            var iterator = keepAlive.makeAsyncIterator()
            _ = await iterator.next()
        }
        let consumer = CCPreviousGroupDrain(handle: d)
        let drain = Task.detached { await consumer.run() }
        let result: GroupResult
        do { result = try await body(&d) }
        catch {
            g.cancelAll()
            gate?.finish()
            let childError = await drain.value
            if error is CancellationError, let childError { throw childError }
            throw error
        }
        gate?.finish()
        if let childError = await drain.value { throw childError }
        return result
    }
}

@available(iOS 17, *)
private func ccMeasureDrain(previous: Bool) async -> (created: Int, early: Int, first: Bool, rejected: Bool) {
    let events = CCGroupEvents()
    var created = 0, early = 0, retainedFirst = false, rejected = false
    let submit: (inout CCThrowingDiscardingTaskGroup<any Error>) async throws -> Void = { d in
        var sdk = unsafeBitCast(d, to: ThrowingDiscardingTaskGroup<any Error>.self)
        sdk.addTask {
            do { try await Task.sleep(nanoseconds: 1_200_000_000) }
            catch { events.mark("cancelled") }
        }
        sdk.addTask { throw CCChildError.sample }
        for _ in 0..<100 {
            if events.seen("cancelled") { break }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        rejected = !sdk.addTaskUnlessCancelled { events.mark("unexpected") }
        // Allow the cancelled keep-alive child to finish before the
        // next batch. Results must drain even across this idle gap.
        try await Task.sleep(nanoseconds: 80_000_000)
        for i in 0..<16 {
            sdk.addTask { throw CCLateError(events, i) }
        }
        for _ in 0..<100 {
            early = (0..<16).filter { events.seen("released-\($0)") }.count
            if early == 16 { break }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        created = (0..<16).filter { events.seen("created-\($0)") }.count
    }
    do {
        if previous {
            try await ccPreviousDiscardingGroup(returning: Void.self, isolation: nil, body: submit)
        } else {
            try await withThrowingDiscardingTaskGroup(returning: Void.self, isolation: nil, body: submit)
        }
    } catch CCChildError.sample { retainedFirst = true }
    catch {}
    return (created, early, retainedFirst, rejected && !events.seen("unexpected"))
}

@available(iOS 18, *)
@inline(never) private func ccGenericNext<I: AsyncIteratorProtocol>(_ i: inout I) async throws -> I.Element? {
    try await i.__cc_nextIsolationDispatch(isolation: nil)
}

@available(iOS 18, *)
@MainActor @_cdecl("cc_selftest_async")
public func cc_selftest_async() {
    let log = CCRoundLog("async"), events = CCGroupEvents()
    Task { @MainActor in
        log.trace("sdk first")
        var firstError = false
        do {
            try await withThrowingDiscardingTaskGroup(returning: Void.self, isolation: nil) {
                (d: inout CCThrowingDiscardingTaskGroup<any Error>) in
                for key in ["a", "b"] {
                    ccSubmit(&d) {
                        do { try await Task.sleep(nanoseconds: 1_800_000_000) }
                        catch { if Task.isCancelled { events.mark(key) } }
                    }
                }
                ccSubmit(&d) {
                    try await Task.sleep(nanoseconds: 60_000_000)
                    events.mark("throw")
                    throw CCChildError.sample
                }
                // Keep the body pending. An implementation that only drains
                // after the body returns must fail both timing assertions.
                for _ in 0..<100 {
                    if events.seen("a") && events.seen("b") { break }
                    try await Task.sleep(nanoseconds: 8_000_000)
                }
            }
        } catch CCChildError.sample { firstError = true }
        catch {}
        log.check(firstError, "rethrow", "sample", firstError ? "sample" : "missing or wrong error")
        for key in ["a", "b"] {
            let ms = events.delay(key)
            log.check((0...200).contains(ms), "cancel-\(key)", "0...200 ms", "\(ms) ms")
        }

        log.trace("sdk control")
        let previous = await ccMeasureDrain(previous: true)
        log.check(previous.created == 16 && previous.early == 0 && previous.first && previous.rejected,
                  "sdkControl", "16 later errors retained until body exits", "\(previous)")
        log.trace("sdk current")
        let current = await ccMeasureDrain(previous: false)
        log.check(current.rejected, "sdkReject", "cancelled", "rejected=\(current.rejected)")
        log.check(current.created == 16 && current.early == 16 && current.first,
                  "sdkDrain", "16 releases before body exit, original error", "\(current)")

        do {
            let v = try await withThrowingDiscardingTaskGroup(returning: Int.self, isolation: nil) {
                (d: inout CCThrowingDiscardingTaskGroup<any Error>) in
                ccSubmit(&d) { events.mark("one") }
                try await Task.sleep(nanoseconds: 30_000_000)
                ccSubmit(&d) {
                    try await Task.sleep(nanoseconds: 70_000_000)
                    events.mark("two")
                }
                return 9
            }
            log.check(v == 9 && events.seen("one") && events.seen("two"), "drain", "both finished",
                      "result=\(v) one=\(events.seen("one")) two=\(events.seen("two"))")
        } catch { log.check(false, "drain", "success", "threw") }

        // A failing body must cancel outstanding work and remain the error
        // observed by its caller, even if a sibling then throws cancellation.
        var bodyError = false
        do {
            try await withThrowingDiscardingTaskGroup(returning: Void.self, isolation: nil) {
                (d: inout CCThrowingDiscardingTaskGroup<any Error>) in
                ccSubmit(&d) {
                    do { try await Task.sleep(nanoseconds: 900_000_000) }
                    catch {
                        if Task.isCancelled { events.mark("body-child") }
                        throw error
                    }
                }
                throw CCChildError.sample
            }
        } catch CCChildError.sample { bodyError = true }
        catch {}
        let bodyCancelled = events.seen("body-child")
        log.check(bodyError && bodyCancelled, "body", "sample and cancelled child",
                  "sample=\(bodyError) cancelled=\(bodyCancelled)")

        let parent = Task.detached { () -> Bool in
            do {
                try await withThrowingDiscardingTaskGroup(returning: Void.self, isolation: nil) {
                    (d: inout CCThrowingDiscardingTaskGroup<any Error>) in
                    ccSubmit(&d) {
                        events.mark("waiting")
                        do { try await Task.sleep(nanoseconds: 950_000_000) }
                        catch { if Task.isCancelled { events.mark("parent-child") } }
                    }
                    try await Task.sleep(nanoseconds: 950_000_000)
                }
            } catch is CancellationError { return Task.isCancelled }
            catch {}
            return false
        }
        for _ in 0..<40 {
            if events.seen("waiting") { break }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        let started = events.seen("waiting")
        parent.cancel()
        let stopped = await parent.value, childStopped = events.seen("parent-child")
        log.check(started && stopped && childStopped, "parent", "parent and child cancelled",
                  "started=\(started) parent=\(stopped) child=\(childStopped)")

        let stream = AsyncStream<Int> { c in c.yield(42); c.finish() }
        var it = stream.makeAsyncIterator()
        let n = await it.next(isolation: nil)
        let end = await it.next(isolation: nil)
        log.check(n == 42 && end == nil, "stream", "42 then nil", "\(String(describing: n)) then \(String(describing: end))")

        for generic in [false, true] {
            let failing = AsyncThrowingStream<Int, any Error> { c in
                c.yield(99)
                c.finish(throwing: CCChildError.sample)
            }
            var throwing = failing.makeAsyncIterator()
            var value: Int?, caught = false
            do {
                if generic {
                    value = try await ccGenericNext(&throwing)
                    _ = try await ccGenericNext(&throwing)
                } else {
                    value = try await throwing.next(isolation: nil)
                    _ = try await throwing.next(isolation: nil)
                }
            } catch CCChildError.sample { caught = true }
            catch {}
            log.check(value == 99 && caught, generic ? "generic" : "throwing", "99 then sample",
                      "value=\(String(describing: value)) caught=\(caught)")
        }
        var stopper: AsyncStream<Int>.Continuation?
        let never = AsyncStream<Int> { stopper = $0 }
        let blocked = Task.detached { () -> Bool in
            var waiting = never.makeAsyncIterator()
            let result = await waiting.next(isolation: nil)
            return result == nil && Task.isCancelled
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        blocked.cancel()
        let ok = await blocked.value
        stopper?.finish()
        log.check(ok, "streamCancel", "nil on cancel", "\(ok)")
        log.done()
    }
}
#endif
