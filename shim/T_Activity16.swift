#if targetEnvironment(simulator)
import ActivityKit
import Darwin
import Foundation

@available(iOS 16.1, *)
private struct CCActivityFixture: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var step: Int
    }
}

@available(iOS 16.1, *)
@_silgen_name("cc16_activity_probe")
private func cc16ActivityProbe<A: ActivityAttributes>(
    _ attributes: A, _ state: A.ContentState, _ date: Date?, _ score: Double
) -> (A.ContentState, Date?, Double)

@_silgen_name("cc16_claude_activity_path")
private func cc16ClaudeActivityPath(_ main: UnsafeRawPointer, _ type: UnsafeRawPointer,
                                    _ witness: UnsafeRawPointer) -> UnsafeMutableRawPointer?

// Only form the actual application's KeyPath with this local attribute.
// Instantiation and equality do not require an activity, permissions or data.
@available(iOS 16.1, *)
@_cdecl("cc_probe_claude_activity_path")
public func ccProbeClaudeActivityPath(_ main: UnsafeRawPointer) -> Int32 {
    typealias Pair = (UnsafeRawPointer, UnsafeRawPointer)
    typealias Expected = KeyPath<Activity<CCActivityFixture>, CCActivityFixture.ContentState>
    let attribute: any ActivityAttributes.Type = CCActivityFixture.self
    guard MemoryLayout.size(ofValue: attribute) == MemoryLayout<Pair>.size else { return 0 }
    let (type, witness) = unsafeBitCast(attribute, to: Pair.self)
    func path() -> Expected? {
        guard let ptr = cc16ClaudeActivityPath(main, type, witness) else { return nil }
        return Unmanaged<AnyKeyPath>.fromOpaque(ptr).takeRetainedValue() as? Expected
    }
    guard let a = path(), let b = path(), a == b, a.hashValue == b.hashValue else { return 0 }
    return 1
}

// The host invokes this C entry on 16.0 too, just as the app invokes the
// relocated ActivityKit symbols. No live activity is requested or modified.
@available(iOS 16.1, *)
@MainActor @_cdecl("cc_selftest_activity16")
public func cc_selftest_activity16() {
    // Local closures only. jf036 saw a 53 s main-thread stall on the 16.1
    // runner after all functional checks had passed.
    let log = CCRoundLog("activity16", timeout: 60)
    var own = Dl_info()
    let flags = RTLD_LAZY | RTLD_NOLOAD | RTLD_FIRST
    let path = "/System/Library/Frameworks/ActivityKit.framework/ActivityKit"
    guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "cc_selftest_activity16"),
          dladdr(address, &own) != 0, let file = own.dli_fname,
          let bridge = dlopen(file, flags) else {
        log.check(false, "shim", "local handle", "missing")
        log.done()
        return
    }
    defer { dlclose(bridge) }
    let kit = dlopen(path, flags) ?? dlopen("/System/Library/PrivateFrameworks/ActivityKit.framework/ActivityKit", flags)
    guard let kit else {
        log.check(false, "framework", "loaded ActivityKit", "missing")
        log.done()
        return
    }
    defer { dlclose(kit) }
    let kitPrefix = "$s11ActivityKit0A"
    let required = [
        "0C14ContentUpdatesV17makeAsyncIteratorAE0G0Vyx__GyF",
        "0C14ContentUpdatesV8IteratorVMn",
        "0C14ContentUpdatesV8IteratorVyx__GScIAAMc",
        "0C14ContentUpdatesVMn",
        "0C14contentUpdatesAC07ContentD0Vyx_GvgTj",
        "0C3end_15dismissalPolicyyAA0A7ContentVy0F5StateQzGSg_AA0a11UIDismissalE0VtYaFTjTu",
        "0C6update_18alertConfigurationyAA0A7ContentVy0F5StateQzG_AA05AlertE0VSgtYaFTjTu",
        "0C6updateyyAA0A7ContentVy0D5StateQzGYaFTjTu",
        "0C7contentAA0A7ContentVy0D5StateQzGvgTj",
        "0C7contentAA0A7ContentVy0D5StateQzGvgTq",
        "0C7contentAA0A7ContentVy0D5StateQzGvpMV",
        "0C7request10attributes7content8pushTypeACyxGx_AA0A7ContentVy0H5StateQzGAA04PushG0VSgtKFZ",
        "5StateO5staleyA2CmFWC",
        "7ContentV14relevanceScoreSdvg",
        "7ContentV5state9staleDate14relevanceScoreACyxGx_10Foundation0F0VSgSdtcfC",
        "7ContentV5statexvg",
        "7ContentV5statexvpMV",
        "7ContentVMa",
        "7ContentV9staleDate10Foundation0E0VSgvg",
        "7ContentVMn"
    ]
    let missing = required.filter { dlsym(bridge, kitPrefix + $0) == nil }
    log.check(missing.isEmpty, "exports", "20 local entries", "missing=\(missing)")
    let newer: Bool
    if #available(iOS 16.2, *) { newer = true } else { newer = false }
    let native = required.filter { dlsym(kit, kitPrefix + $0) != nil }.count
    log.check(native == (newer ? required.count : 0), "system", "20 at 16.2+ and 0 before", "native=\(native)")
    func tag(_ handle: UnsafeMutableRawPointer, _ name: String) -> UInt32? {
        dlsym(handle, kitPrefix + "5StateO" + name + "yA2CmFWC")?.load(as: UInt32.self)
    }
    let stale = tag(bridge, "5stale")
    let expect = tag(kit, newer ? "5stale" : "6active")
    log.check(stale != nil && stale == expect && stale != tag(kit, "5ended"), "case",
              "native stale or active, distinct from ended", "value=\(String(describing: stale))")
    let enabled = ActivityAuthorizationInfo().areActivitiesEnabled
    log.check(ActivityState.active != ActivityState.ended, "metadata", "distinct states", "enabled=\(enabled)")

    typealias State = CCActivityFixture.ContentState
    let date = Date(timeIntervalSinceReferenceDate: 123)
    let item = CCActivityContent(state: State(step: 2), staleDate: date, relevanceScore: 0.75)
    log.check(item.state.step == 2 && item.staleDate == date && item.relevanceScore == 0.75,
              "content", "all fields retained", "score=\(item.relevanceScore)")

    let component = \CCActivityContent<State>.state
    let direct = \Activity<CCActivityFixture>.g16_content.state
    let combined = (\Activity<CCActivityFixture>.g16_content).appending(path: component)
    log.check(item[keyPath: component].step == 2 && direct == combined,
              "keypath", "content.state, direct and composed", "equal=\(direct == combined)")

    let received = cc16ActivityProbe(CCActivityFixture(), item.state, item.staleDate, item.relevanceScore)
    log.check(received.0 == item.state && received.1 == (newer ? date : nil) &&
              received.2 == (newer ? 0.75 : 0), "transport", "native content or legacy state only",
              "hasDate=\(received.1 != nil) score=\(received.2)")

    let stream = Activity<CCActivityFixture>.g16_ContentUpdates {
        var step = 0
        return {
            step += 1
            if step == 1 { return (State(step: step), nil, 0) }
            if step == 2 { return (item.state, item.staleDate, item.relevanceScore) }
            return nil
        }
    }
    Task { @MainActor in
        let ok = try? await ccVerifyActivitySequence(stream)
        log.check(ok == true, "sequence", "two subscribers, old and new content, stable end",
                  "complete=\(ok == true)")
        log.done()
    }
}

@available(iOS 16.1, *)
@inline(never)
private func ccVerifyActivitySequence<S: AsyncSequence>(_ events: S) async throws -> Bool
where S.Element == CCActivityContent<CCActivityFixture.ContentState> {
    var first = events.makeAsyncIterator()
    var second = events.makeAsyncIterator()
    let old = try await first.next()
    let new = try await first.next()
    let other = try await second.next()
    let done = try await first.next()
    let again = try await first.next()
    return old?.state.step == 1 && old?.staleDate == nil && old?.relevanceScore == 0 &&
        new?.state.step == 2 && new?.staleDate != nil && new?.relevanceScore == 0.75 &&
        other?.state.step == 1 && done == nil && again == nil
}
#endif
