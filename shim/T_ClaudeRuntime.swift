#if targetEnvironment(simulator)
import Foundation

@_silgen_name("cc_runtime_sync_probe")
private func ccRuntimeSyncProbe() -> Int32

private enum CCRuntimeTestError: Error { case sample }
private struct CCNeverProbe: Decodable {
    init(from decoder: Decoder) throws { try ccNeverDecode(decoder) }
}

@_silgen_name("cc_atomic_ref_load")
private func ccTestRefLoad(_ slot: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
@_silgen_name("cc_atomic_ref_store")
private func ccTestRefStore(_ desired: UnsafeMutableRawPointer, _ slot: UnsafeMutableRawPointer)
    -> UnsafeMutableRawPointer

private final class CCRuntimeRef {}
private func ccTestReference() -> Bool {
    weak var a: CCRuntimeRef?, b: CCRuntimeRef?
    var ok = false
    autoreleasepool {
        let first = CCRuntimeRef(), second = CCRuntimeRef()
        a = first
        b = second
        var storage: UnsafeMutableRawPointer?
        withUnsafeMutablePointer(to: &storage) { slot in
            guard ccTestRefLoad(slot) == nil else { return }
            let winner = ccTestRefStore(Unmanaged.passRetained(first).toOpaque(), slot)
            let existing = ccTestRefStore(Unmanaged.passRetained(second).toOpaque(), slot)
            let installed = Unmanaged<CCRuntimeRef>.fromOpaque(winner).takeRetainedValue()
            let retained = Unmanaged<CCRuntimeRef>.fromOpaque(existing).takeRetainedValue()
            guard let raw = ccTestRefLoad(slot) else { return }
            let load = Unmanaged<CCRuntimeRef>.fromOpaque(raw).takeRetainedValue()
            ok = installed === first && retained === first && load === first
        }
        if let storage { Unmanaged<CCRuntimeRef>.fromOpaque(storage).release() }
    }
    return ok && a == nil && b == nil
}

private actor CCRuntimeEvents {
    var values = Set<Int>()
    func mark(_ n: Int) { values.insert(n) }
}

private struct CCRuntimeWord: CCAtomicRepresentable {
    let value: UInt
    static func encodeAtomicRepresentation(_ word: consuming Self) -> UInt { word.value }
    static func decodeAtomicRepresentation(_ storage: consuming UInt) -> Self { Self(value: storage) }
}
@inline(never)
private func ccRoundTrip<T: CCAtomicRepresentable>(_ x: T) -> T {
    T.decodeAtomicRepresentation(T.encodeAtomicRepresentation(x))
}

@available(iOS 18, *)
@MainActor @_cdecl("cc_selftest_claude_runtime")
public func ccSelftestClaudeRuntime() {
    let log = CCRoundLog("claude_runtime")
    let job = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "$ss3JobVyABs08ExecutorA0VncfC")
    log.check(job != nil, "job", "executor conversion resolved", "found=\(job != nil)")
    let keys = Set((0..<512).map { ccOffsetKeyPath(root: Int.self, value: Void.self, offset: $0) })
    log.check(keys.count == 512 && keys.contains(ccOffsetKeyPath(root: Int.self, value: Void.self, offset: 42))
              && !keys.contains(ccOffsetKeyPath(root: Int.self, value: String.self, offset: 42)),
              "keyPath", "512 unique, same tuple equal", "count=\(keys.count)")
    do {
        _ = try JSONDecoder().decode(CCNeverProbe.self, from: Data("0".utf8))
        log.check(false, "never", "typeMismatch", "decoded")
    } catch DecodingError.typeMismatch(let type, _) {
        log.check(type == Never.self, "never", "typeMismatch Never", "\(type)")
    } catch { log.check(false, "never", "typeMismatch", "other error") }

    var lhs = CCRangeSet(0..<4)
    lhs.formUnion(CCRangeSet(4..<8))
    lhs.formUnion(CCRangeSet(10..<14))
    var rhs = CCRangeSet(1..<2)
    rhs.formUnion(CCRangeSet(5..<11))
    let split = lhs.subtracting(rhs)
    log.check(Array(split.ranges) == [0..<1, 2..<5, 11..<14], "subtract", "three gaps", "\(Array(split.ranges))")
    log.check(split.isSubset(of: lhs) && !lhs.isSubset(of: split) && lhs.subtracting(lhs).isEmpty
              && !rhs.isSubset(of: lhs) && CCRangeSet<Int>().isSubset(of: rhs),
              "subset", "strict subset and empty", "\(Array(lhs.ranges))")
    let sizes = [MemoryLayout<CCAtomicLazyReference<CCRuntimeRef>>.size,
                 MemoryLayout<CCDiscardingTaskGroup>.size, MemoryLayout<CCUnownedTaskExecutor>.size,
                 MemoryLayout<any CCTaskExecutor>.size]
    log.check(sizes == [8, 8, 16, 16], "abi", "[8,8,16,16]", "\(sizes)")
    let ref = ccTestReference()
    log.check(ref, "reference", "first wins, both released", "\(ref)")
    let sync = ccRuntimeSyncProbe()
    log.check(sync == 0, "sync", "wait, timeout, wake one and all", "status=\(sync)")
    let word = ccRoundTrip(CCRuntimeWord(value: 73))
    let byte = CCAtomicStorage<Bool>(representation: 1)
    let metatype = unsafeBitCast(type(of: byte), to: UnsafePointer<UInt>.self)
    log.check(word.value == 73 && ccRoundTrip(true) && !ccRoundTrip(false)
              && MemoryLayout.size(ofValue: byte) == 1 && metatype[3] != 0
              && metatype[2] == unsafeBitCast(Bool.self, to: UInt.self),
              "atomic", "73 and constrained Bool", "word=\(word.value) boolSize=\(MemoryLayout.size(ofValue: byte)) witness=\(metatype[3] != 0)")

    Task { @MainActor in
        let main = Task<Bool, Never>.ccStartOnMainActor(priority: nil) { Thread.isMainThread }
        let isMain = await main.value
        log.check(isMain, "main", "main thread", "\(isMain)")
        let failing = Task<Int, any Error>.ccStartOnMainActor(priority: .userInitiated) {
            throw CCRuntimeTestError.sample
        }
        var caught = false
        do { _ = try await failing.value } catch CCRuntimeTestError.sample { caught = true } catch {}
        log.check(caught, "mainThrow", "sample", "\(caught)")

        let global = ccGlobalConcurrentExecutor()
        let unownedRef = global.asUnownedTaskExecutor()
        let result = await withTaskExecutorPreference(global, isolation: MainActor.shared) { 17 }
        log.check(unownedRef.identity == 0 && unownedRef.implementation == 0 && result == 17,
                  "preference", "generic executor, 17", "\(result)")
        let serial = CCQueueExecutor.for(DispatchQueue(label: "compat16.runtime"))
        let a = unsafeBitCast(serial.g16_asUnownedSerialExecutor(), to: (UInt, UInt).self)
        let b = unsafeBitCast(serial.asUnownedSerialExecutor(), to: (UInt, UInt).self)
        log.check(a == b, "serial", "ordinary serial reference", "same=\(a == b)")

        let stream = AsyncStream<Int> { c in c.yield(1); c.yield(2); c.finish() }
        var it = stream.dropFirst().makeAsyncIterator()
        let n = await it.g16_next(isolation: MainActor.shared)
        let end = await it.g16_next(isolation: MainActor.shared)
        log.check(n == 2 && end == nil, "dropFirst", "2 then nil", "\(String(describing: n))")
        let events = CCRuntimeEvents()
        let groupResult = await withDiscardingTaskGroup(returning: Int.self, isolation: MainActor.shared) {
            (d: inout CCDiscardingTaskGroup) in
            var sdk = unsafeBitCast(d, to: DiscardingTaskGroup.self)
            sdk.addTask { await events.mark(1) }
            await Task.yield()
            sdk.addTask { await events.mark(2) }
            return 11
        }
        let values = await events.values
        log.check(groupResult == 11 && values == [1, 2], "group", "11 and both children", "\(groupResult) \(values)")
        let rejected = await withDiscardingTaskGroup(returning: Bool.self, isolation: nil) {
            (d: inout CCDiscardingTaskGroup) in
            d.cancelAll()
            var sdk = unsafeBitCast(d, to: DiscardingTaskGroup.self)
            return !sdk.addTaskUnlessCancelled {}
        }
        log.check(rejected, "cancel", "no new submissions", "\(rejected)")
        log.done()
    }
}
#endif
