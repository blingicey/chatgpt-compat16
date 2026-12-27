#if targetEnvironment(simulator)
import Foundation

private actor CCStd342Counter {
    private(set) var count = 0
    private(set) var cancelled = 0
    func recordSubmission() {
        if Task.isCancelled { cancelled += 1 } else { count += 1 }
    }
    func add() { count += 1 }
}

private func ccStd342Cancel() { withUnsafeCurrentTask { $0?.cancel() } }

// The 16.4 path must keep rejecting synchronously. On older runtimes
// verify cancellation of any late child that the native group admits.
private func ccStd342SubmissionOK(_ rejected: Bool, _ cancelled: Int) -> Bool {
    if #available(iOS 16.4, *) { return rejected && cancelled == 0 }
    return cancelled == (rejected ? 0 : 1)
}

// A continuation keeps the producer inside the group until cancel() returns.
// Both the owner and the cancelling call run off the main queue, so the
// independent CCRoundLog deadline can still record a deadlock as a failure.
@available(iOS 17, *)
@MainActor private func ccStd342ExternalCancel(_ log: CCRoundLog, fromTask: Bool) async {
    let name = fromTask ? "cancel.task" : "cancel.queue"
    let children = CCStd342Counter()
    typealias Pause = CheckedContinuation<Bool, Never>
    var sender: AsyncStream<Pause>.Continuation!
    let ready = AsyncStream<Pause> { sender = $0 }
    let signal = sender!
    let owner = Task.detached {
        await withDiscardingTaskGroup(returning: (Bool, Bool, Bool).self, isolation: nil) {
            (handle: inout CCDiscardingTaskGroup) in
            var sdk = unsafeBitCast(handle, to: DiscardingTaskGroup.self)
            sdk.addTask {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { await children.add() }
            }
            let sourceOK = await withCheckedContinuation { (pause: Pause) in
                signal.yield(pause)
                signal.finish()
            }
            let rejected = !sdk.addTaskUnlessCancelled { await children.recordSubmission() }
            return (sourceOK, Task.isCancelled, rejected)
        }
    }
    for await pause in ready {
        log.trace("\(name) producer paused")
        let cancel: @Sendable () -> Void = {
            let isTask = withUnsafeCurrentTask { $0 != nil }
            owner.cancel()
            pause.resume(returning: isTask == fromTask)
        }
        if fromTask {
            Task.detached { cancel() }
        } else {
            DispatchQueue.global().async(execute: cancel)
        }
    }
    let (sourceOK, cancelled, rejected) = await owner.value
    let count = await children.count
    let late = await children.cancelled
    log.check(sourceOK && cancelled && ccStd342SubmissionOK(rejected, late) && count == 1, name,
              "external cancellation reaches all children",
              "sourceOK=\(sourceOK) cancelled=\(cancelled) rejected=\(rejected) children=\(count) lateCancelled=\(late)")
}

// Use the SDK's client-emitted addTask, including its discarding flag.
@available(iOS 17, *)
@MainActor @_cdecl("cc_selftest_std342")
public func cc_selftest_std342() {
    let log = CCRoundLog("std342")
    let data = Array(0..<20)[3..<15]
    var removed = CCRangeSet([11..<13, 7..<8, 4..<6, 12..<14, 8..<8].lazy)
    let inserted = removed.insert(6, within: data)
    let repeated = removed.insert(5, within: data)
    let ranges = Array(removed.ranges)
    log.check(inserted && !repeated && ranges == [4..<8, 11..<14], "insert",
              "coalesced, duplicate refused", "\(inserted) \(repeated) \(ranges)")
    let superset = CCRangeSet([3..<9, 11..<15])
    let gap = CCRangeSet([3..<6, 7..<15])
    log.check(removed.isSubset(of: superset) && removed.isSubset(of: removed) &&
              !removed.isSubset(of: gap) && !superset.isSubset(of: removed) &&
              CCRangeSet<Int>().isSubset(of: removed), "subset", "bounds and gaps", "\(ranges)")

    let kept = data.removingSubranges(removed)
    let mapped = Array(kept.lazy.flatMap { [$0, -$0] })
    log.check(mapped == [3, -3, 8, -8, 9, -9, 10, -10, 14, -14],
              "lazy", "skip the excluded ranges", "\(mapped)")
    let a = kept.index(after: kept.startIndex)
    let b = kept.index(a, offsetBy: 3)
    let part = kept[a..<b]
    log.check(a.base == 8 && b.base == 14 && part.startIndex == a && part.endIndex == b &&
              Array(part) == [8, 9, 10], "index", "original indices in subsequence", "\(a.base)..<\(b.base)")
    log.check(data.removingSubranges(CCRangeSet(3..<15)).isEmpty &&
              Array(data.removingSubranges(CCRangeSet<Int>())) == Array(data) &&
              [Int]().removingSubranges(CCRangeSet<Int>()).isEmpty, "edges", "all/none/empty", "slices")
    let text = "a🇰🇷b🥝c"
    var drop = CCRangeSet<String.Index>()
    drop.insert(text.index(after: text.startIndex), within: text)
    let remaining = String(text.removingSubranges(drop))
    log.check(remaining == "ab🥝c", "unicode", "ab🥝c", remaining)

    let object = NSObject()
    let shared: ContiguousArray<AnyObject> = [object]
    var buffer = shared
    buffer.__cc_reserveCapacityImpl(minimumCapacity: 1, growForAppend: false)
    let distinct = shared.withUnsafeBufferPointer { old in
        buffer.withUnsafeBufferPointer { new in old.baseAddress != new.baseAddress }
    }
    buffer.__cc_reserveCapacityImpl(minimumCapacity: 32, growForAppend: true)
    buffer.__cc_appendElementAssumeUniqueAndCapacity(1, newElement: NSObject())
    buffer.__cc_endMutation()
    log.check(distinct && shared.count == 1 && buffer.count == 2 && buffer.capacity >= 32 &&
              buffer[0] === object, "reserve", "unique, preserved and grown",
              "unique=\(distinct) capacity=\(buffer.capacity) count=\(buffer.count)")

    Task { @MainActor in
        let counter = CCStd342Counter()
        let value = await withDiscardingTaskGroup(returning: Int.self, isolation: MainActor.shared) {
            (handle: inout CCDiscardingTaskGroup) in
            var sdk = unsafeBitCast(handle, to: DiscardingTaskGroup.self)
            for _ in 0..<8 { sdk.addTask { await counter.add() } }
            try? await Task.sleep(nanoseconds: 40_000_000)
            sdk.addTask {
                try? await Task.sleep(nanoseconds: 20_000_000)
                await counter.add()
            }
            return 42
        }
        let final = await counter.count
        log.check(value == 42 && final == 9, "join", "result and all children",
                  "result=\(value) count=\(final)")
        let refused = await _unsafeInheritExecutor_withTaskGroup(of: Void.self, returning: Bool.self) { native in
            native.cancelAll()
            return !native.addTaskUnlessCancelled {}
        }
        log.check(refused, "nativeCancel", "native group rejects after cancelAll", "rejected=\(refused)")
        let cancelled = await Task.detached {
            await withDiscardingTaskGroup(returning: Bool.self, isolation: nil) {
                (handle: inout CCDiscardingTaskGroup) in
                var sdk = unsafeBitCast(handle, to: DiscardingTaskGroup.self)
                ccStd342Cancel()
                return !sdk.addTaskUnlessCancelled { await counter.recordSubmission() }
            }
        }.value
        let after = await counter.count
        let late = await counter.cancelled
        log.check(ccStd342SubmissionOK(cancelled, late) && after == 9, "cancel", "no uncancelled submission",
                  "rejected=\(cancelled) count=\(after) lateCancelled=\(late)")
        await ccStd342ExternalCancel(log, fromTask: true)
        await ccStd342ExternalCancel(log, fromTask: false)
        log.done()
    }
}
#endif
