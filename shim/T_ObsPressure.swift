#if targetEnvironment(simulator)
import UIKit
import SwiftUI

// Back-pressure of the Observation bridge: after an expensive render the next refresh has to leave the main
// run loop idle for about as long as the render took; the last written value must always arrive; cheap
// renders must not be postponed at all.

private func ccPressureNow() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
// Refreshes held, time held (ns), renders timed, last render (ns), enabled, first forces, of those evaluated once.
private func ccPressureStats() -> [UInt] {
    var values = [UInt](repeating: 0, count: 8)
    if let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_pressure") {
        unsafeBitCast(p, to: (@convention(c) (UnsafeMutablePointer<UInt>) -> Void).self)(&values)
    }
    return values
}

@available(iOS 17.0, *)
private final class CCPressureProbe {
    let slow = CCTModel(), fast = CCTModel()
    var cost: UInt32 = 0                        // microseconds the slow body takes, 0 = it is cheap
    var spans: [(UInt64, UInt64)] = []          // evaluations of the slow body while it is expensive
    var slowLatest = -1
    var fastSeen: [Int: UInt64] = [:]           // when the fast body first showed a value
    var fastLatest = -1, fastRuns = 0
    var up = 0, down = 0, burst = 100           // write counters of the three sources
}
@available(iOS 17.0, *)
private struct CCPressureSlow: View {
    let p: CCPressureProbe
    var body: some View {
        let began = ccPressureNow(), x = p.slow.x
        if p.cost > 0 {
            usleep(p.cost)
            p.spans.append((began, ccPressureNow()))
        }
        p.slowLatest = x
        return Text("slow \(x)")
    }
}
@available(iOS 17.0, *)
private struct CCPressureFast: View {
    let p: CCPressureProbe
    var body: some View {
        let x = p.fast.x
        if p.fastSeen[x] == nil { p.fastSeen[x] = ccPressureNow() }
        p.fastLatest = x
        p.fastRuns += 1
        return Text("fast \(x)")
    }
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_obspressure")
public func cc_selftest_obspressure() {
    let log = CCRoundLog("obspressure", afterHost: true), p = CCPressureProbe()
    guard let window = log.host(VStack { CCPressureSlow(p: p); CCPressureFast(p: p); CCObsPumpView() }) else { return }
    func after(_ seconds: Double, _ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: action)
    }
    log.afterInitialLayout(in: window) {
        let start = ccPressureStats()
        // 1. Expensive renders (30 ms each) under writes that never pause: every 3 ms from a background
        //    thread and every 7 ms from the main thread, for 1.2 s.
        p.cost = 30_000
        let queue = DispatchQueue(label: "cc.pressure")
        let worker = DispatchSource.makeTimerSource(queue: queue), main = DispatchSource.makeTimerSource(queue: .main)
        worker.schedule(deadline: .now(), repeating: .milliseconds(3)); worker.setEventHandler { p.up += 1; p.slow.x = p.up }
        main.schedule(deadline: .now(), repeating: .milliseconds(7)); main.setEventHandler { p.down -= 1; p.slow.x = p.down }
        worker.resume(); main.resume()
        after(1.2) {
            worker.cancel(); main.cancel()
            queue.sync {}
            p.slow.x = 777_777                  // the last write of the storm
            let spans = p.spans
            after(0.6) {
                let held = ccPressureStats()
                // Idle time after each evaluation, relative to what that evaluation cost (capped like the bridge).
                var ratios: [Double] = []
                for i in spans.indices.dropLast() {
                    let cost = min(Double(spans[i].1 - spans[i].0), 100e6)
                    ratios.append(Double(spans[i + 1].0 &- spans[i].1) / cost)
                }
                ratios.sort()
                let median = ratios.isEmpty ? 0 : ratios[ratios.count / 2]
                log.check(spans.count >= 4 && median >= 0.8, "spaced", "idle time of at least 0.8 x the render after most renders",
                          "renders=\(spans.count) median_idle_ratio=\(String(format: "%.2f", median)) min=\(String(format: "%.2f", ratios.first ?? 0)) writes=\(p.up - p.down)")
                log.check(held[0] > start[0] && held[1] > start[1], "held", "refreshes were postponed",
                          "held=\(held[0] - start[0]) held_ms=\((held[1] - start[1]) / 1_000_000) enabled=\(held[4]) last_render_ms=\(held[3] / 1_000_000)")
                log.check(p.slowLatest == 777_777, "final", "the last value is shown", "shown=\(p.slowLatest)")
                // 2. Cheap renders: separate writes, each must be shown promptly and none may be postponed.
                p.cost = 0
                after(0.3) {
                    let before = ccPressureStats(), runs = p.fastRuns
                    var written: [Int: UInt64] = [:]
                    for i in 1...12 {
                        after(Double(i - 1) * 0.06) { written[i] = ccPressureNow(); p.fast.x = i }
                    }
                    after(0.06 * 11 + 0.3) {
                        let now = ccPressureStats()
                        var late: [Double] = []
                        for i in 1...12 {
                            if let w = written[i], let s = p.fastSeen[i] { late.append(Double(s &- w) / 1e6) }
                        }
                        late.sort()
                        let mid = late.isEmpty ? -1 : late[late.count / 2]
                        log.check(late.count == 12 && mid < 120 && now[0] == before[0], "cheap", "12 values shown, none postponed",
                                  "shown=\(late.count) median_ms=\(String(format: "%.0f", mid)) max_ms=\(String(format: "%.0f", late.last ?? -1)) held=\(now[0] - before[0])")
                        // The first refresh of a body evaluates it once, like every later one.
                        log.check(p.fastRuns - runs == 12, "once", "one evaluation per write", "evaluations=\(p.fastRuns - runs) writes=12")
                        // 3. A burst of cheap writes: still no waiting worth mentioning, and the last value arrives.
                        let burst = DispatchSource.makeTimerSource(queue: .main)
                        burst.schedule(deadline: .now(), repeating: .milliseconds(4))
                        burst.setEventHandler { p.burst += 1; p.fast.x = p.burst; if p.burst == 180 { burst.cancel() } }
                        burst.resume()
                        after(0.32 + 0.35) {
                            let end = ccPressureStats()
                            log.check(p.fastLatest == 180 && end[0] - now[0] <= 2, "burst", "last value shown, at most 2 refreshes postponed",
                                      "shown=\(p.fastLatest) held=\(end[0] - now[0]) held_ms=\((end[1] - now[1]) / 1_000_000) renders=\(end[2] - now[2])")
                            log.done()
                        }
                    }
                }
            }
        }
    }
}
#endif
