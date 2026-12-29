#if targetEnvironment(simulator)
import ActivityKit
import Foundation

// Start, read, update and end a real local activity through the entries the apps are bound to. The fixture has no
// widget extension, exactly like the packages for the phone. Nothing is pushed and no account is involved.
@available(iOS 16.1, *)
private struct CCLiveFixture: ActivityAttributes {
    struct ContentState: Codable, Hashable { var step: Int; var title: String }
    var call: String
}

@available(iOS 16.1, *)
@MainActor @_cdecl("cc_selftest_activitylive16")
public func cc_selftest_activitylive16() {
    let log = CCRoundLog("activitylive16", timeout: 60)
    Task { @MainActor in
        await ccLiveActivity(log)
        log.done()
    }
}

@available(iOS 16.1, *)
@MainActor private func ccLiveActivity(_ log: CCRoundLog) async {
    typealias State = CCLiveFixture.ContentState
    let enabled = ActivityAuthorizationInfo().areActivitiesEnabled
    log.check(enabled, "enabled", "live activities allowed for the fixture", "enabled=\(enabled)")
    let first = State(step: 1, title: "Connecting"), date = Date().addingTimeInterval(600)
    let live: Activity<CCLiveFixture>
    do {
        live = try Activity<CCLiveFixture>.cc16Start(
            attributes: CCLiveFixture(call: "fixture"),
            content: CCActivityContent(state: first, staleDate: date, relevanceScore: 100), pushType: nil)
    } catch {
        // iOS 16.0 has the framework but refuses every activity of an app; the apps then get this error, as from Apple.
        if ProcessInfo.processInfo.operatingSystemVersion.minorVersion == 0 {
            log.check(true, "refused", "an error on iOS 16.0", "error=\(error)")
        } else {
            log.check(false, "request", "a running activity", "error=\(error)")
        }
        return
    }
    log.check(live.activityState == .active && live.attributes.call == "fixture", "request", "active, with its attributes",
              "state=\(live.activityState)")
    let read = live.cc16Snapshot()
    log.check(read.state == first, "read", "\(first)", "state=\(read.state) score=\(read.relevanceScore)")
    log.check(Activity<CCLiveFixture>.activities.contains { $0.id == live.id }, "list", "listed", "")

    let changes = live.cc16Snapshots()
    let seen = Task { () -> [Int] in
        var steps = [Int]()
        for await item in changes { steps.append(item.state.step); if item.state.step == 3 { break } }
        return steps
    }
    let states = live.activityStateUpdates
    let ended = Task { () -> Bool in
        for await state in states where state == .ended || state == .dismissed { return true }
        return false
    }
    try? await Task.sleep(nanoseconds: 500_000_000)
    await live.cc16Replace(CCActivityContent(state: State(step: 2, title: "In call"), staleDate: nil, relevanceScore: 100))
    try? await Task.sleep(nanoseconds: 500_000_000)
    let second = live.cc16Snapshot().state.step
    log.check(second == 2, "update", "2", "step=\(second)")
    await live.cc16Replace(CCActivityContent(state: State(step: 3, title: "Muted"), staleDate: nil, relevanceScore: 50),
                           alert: AlertConfiguration(title: "Call", body: "Muted", sound: .default))
    try? await Task.sleep(nanoseconds: 1_000_000_000)
    let third = live.cc16Snapshot().state.step
    log.check(third == 3, "alert", "3", "step=\(third)")
    seen.cancel()
    let steps = await seen.value        // may begin with the content it was started with
    log.check(steps == [2, 3] || steps == [1, 2, 3], "events", "each update once, in order", "steps=\(steps)")
    await live.cc16Finish(CCActivityContent(state: State(step: 4, title: "Ended"), staleDate: nil, relevanceScore: 0),
                          policy: .immediate)
    try? await Task.sleep(nanoseconds: 1_000_000_000)
    ended.cancel()
    let over = await ended.value
    log.check(over, "end.event", "told that it ended", "event=\(over)")
    log.check(live.activityState == .ended || live.activityState == .dismissed, "end", "ended", "state=\(live.activityState)")
}
#endif
