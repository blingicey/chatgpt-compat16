#if targetEnvironment(simulator)
import UIKit
import SwiftUI
import Combine

private let ccRootTestEvent = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_root")
    .map { unsafeBitCast($0, to: (@convention(c) (Int32) -> Void).self) }
private func ccObservationLog() -> String {
    let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("GPTCompat16.log")
    return (try? String(contentsOf: file, encoding: .utf8)) ?? ""
}
@MainActor @_cdecl("cc_selftest_trailing")
public func cc_selftest_trailing() {
    let log = CCRoundLog("trailing")
    guard let event = ccRootTestEvent, Bundle.main.bundleIdentifier == "org.compat16.fixture" else {
        log.check(false,"fixture","fixture probe","unavailable"); log.done(); return
    }
    let box = CCLazyWindowContent { Text("Test") }
    box.live = true
    func burst() { for _ in 0..<6 { event(0); event(1) } }
    let start = DispatchTime.now().uptimeNanoseconds
    var changes: [UInt64] = []
    let watcher = box.$rebuild.dropFirst().sink { _ in
        changes.append((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        // Submit the second burst after the first rebuild actually commits.
        // Two independent timers can both run before a busy main queue flushes.
        if changes.count == 1 {
            DispatchQueue.main.async {
                burst()
                event(-2) // The other registrar still needs its trailing rebuild.
            }
        }
    }
    burst()
    DispatchQueue.main.asyncAfter(deadline: .now() + 4.6) {
        watcher.cancel()
        let immediate = changes.filter { $0 < 3000 }
        let trailing = changes.filter { $0 >= 3000 }
        log.check(!immediate.isEmpty, "initial", "initial burst delivered", "times_ms=\(changes)")
        log.check(immediate.count == 1, "cooldown", "one early batch", "early=\(immediate.count)")
        log.check(trailing.count == 1 && box.rebuild == 2, "last", "one trailing refresh", "late=\(trailing.count) total=\(box.rebuild)")
        event(-1)
        CCLazyWindowContent.all.removeValue(forKey: box.token)
        log.done()
    }
}

// Observe the real published generations across two complete three-second
// cooldowns. The fixture is isolated so no unrelated window can request one.
@MainActor @_cdecl("cc_selftest_rootcancel")
public func cc_selftest_rootcancel() {
    let log = CCRoundLog("rootcancel")
    guard let event = ccRootTestEvent, Bundle.main.bundleIdentifier == "org.compat16.fixture" else {
        log.check(false,"fixture","fixture probe","unavailable"); log.done(); return
    }
    let box = CCLazyWindowContent { Text("Cancel") }
    box.live = true
    event(0); event(0)
    // Let the allowed writes flush before suppressing the third one.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
        log.check(box.rebuild == 1, "first", "one batch", "count=\(box.rebuild)")
        event(0)
        event(-1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.35) {
            let previous = box.rebuild
            log.check(previous == 1, "forgotten", "no late rebuild", "count=\(previous)")
            event(0); event(0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                log.check(box.rebuild == previous + 1, "next", "one new batch", "count=\(box.rebuild)")
                event(0) // suppressed
                event(1) // a different key rebuilds every live root
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.35) {
                    log.check(box.rebuild == previous + 2, "covered", "one covering rebuild",
                              "additional=\(box.rebuild - previous)")
                    event(-1)
                    CCLazyWindowContent.all.removeValue(forKey: box.token)
                    log.done()
                }
            }
        }
    }
}

// A whole-window rebuild runs every onAppear and task of the content again.
// Model content that writes, on appear, the key its root read. The rebuild
// must not feed itself, with the same object or with one made by the rebuild.
private let ccRootTestArmed = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_trailing")
    .map { unsafeBitCast($0, to: (@convention(c) () -> Int32).self) }

@MainActor private func ccRootLoopFixture(_ name: String) -> (CCRoundLog, CCLazyWindowContent, UIHostingController<Text>)? {
    // Run alone, this is the first SwiftUI code of the fixture process.
    // AttributeGraph has no per-thread state before the first view graph.
    // Made before the report starts its clock: the first view can be slow.
    let graph = UIHostingController(rootView: Text("Loop"))
    graph.loadViewIfNeeded()
    let log = CCRoundLog(name)
    guard ccRootTestEvent != nil, ccRootTestArmed != nil, Bundle.main.bundleIdentifier == "org.compat16.fixture" else {
        log.check(false,"fixture","fixture probe","unavailable"); log.done(); return nil
    }
    let box = CCLazyWindowContent { Text("Loop") }
    box.live = true
    return (log, box, graph)
}

@MainActor @_cdecl("cc_selftest_rootloop")
public func cc_selftest_rootloop() {
    guard let (log, box, graph) = ccRootLoopFixture("rootloop"), let event = ccRootTestEvent,
          let armed = ccRootTestArmed else { return }
    var count = 0
    let watcher = box.$rebuild.dropFirst().sink { _ in
        count += 1
        if count < 400 { DispatchQueue.main.async { event(0) } }    // the same object writes on appear
    }
    event(0)
    DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) {
        // Two direct rebuilds, the delayed one, and the two it causes.
        log.check((3...5).contains(count), "burst", "3...5 rebuilds", "count=\(count)")
        log.check(armed() == 0, "settles", "no further delayed rebuild", "armed=\(armed())")
        let settled = count
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            log.check(count == settled, "quiet", "no further rebuild", "added=\(count - settled)")
            watcher.cancel()
            event(-1)
            withExtendedLifetime(graph) {}
            CCLazyWindowContent.all.removeValue(forKey: box.token)
            log.done()
        }
    }
}

@MainActor @_cdecl("cc_selftest_rootstorm")
public func cc_selftest_rootstorm() {
    guard let (log, box, graph) = ccRootLoopFixture("rootstorm"), let event = ccRootTestEvent else { return }
    var count = 0, feeding = true
    let watcher = box.$rebuild.dropFirst().sink { _ in
        count += 1
        guard feeding, count < 400 else { return }
        DispatchQueue.main.async {
            event(-1)       // the rebuilt content owns a new object: no per-key history
            event(0)
        }
    }
    event(-1); event(0)
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        let storm = count
        log.check(storm >= 5 && storm <= 20, "capped", "5...20 rebuilds", "count=\(storm)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            log.check(count == storm, "stopped", "no further rebuild", "added=\(count - storm)")
            feeding = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) {
                let last = count
                event(-1); event(0)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    log.check(count == last + 1, "recovers", "a write after the pause is shown", "added=\(count - last)")
                    watcher.cancel()
                    event(-1)
                    withExtendedLifetime(graph) {}
                    CCLazyWindowContent.all.removeValue(forKey: box.token)
                    log.done()
                }
            }
        }
    }
}

@available(iOS 17.0, *)
private final class CCWriteProbe {
    let model = CCTModel()
    var writer = 0, sibling = -1
    var running = false
    var latest = -1
}
@available(iOS 17.0, *)
private struct CCWriteBack: View {
    let p: CCWriteProbe
    @State private var marker = 0
    var body: some View {
        let x = p.model.x
        p.latest = x
        if p.running {
            p.writer += 1
            if p.writer < 12 { p.model.x = x }
        }
        return Text("\(x) \(marker)")
    }
}
@available(iOS 17.0, *)
private struct CCSibling: View {
    let p: CCWriteProbe
    var body: some View {
        let x = p.model.x
        p.sibling = x
        return Text(String(x))
    }
}
@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_obsqueue")
public func cc_selftest_obsqueue() {
    let log = CCRoundLog("obsqueue", afterHost: true), p = CCWriteProbe()
    guard let window = log.host(VStack { CCWriteBack(p:p); CCSibling(p:p) }) else { return }
    log.afterInitialLayout(in: window) {
        let before = ccObsTestStats()
        CCObsPump.shared.testOffscreen = true
        p.running = true
        p.model.x = 8
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            CCObsPump.shared.testOffscreen = false
            let at = ccObsTestStats()
            log.check(at[1] == before[1] && p.latest == 0, "blocked","no unlocked drain","direct=\(at[1] - before[1]) x=\(p.latest)")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            let after = ccObsTestStats()
            log.check(p.latest == 8 && p.sibling == 8 && after[0] > before[0] && after[1] == before[1],
                      "delivery","SwiftUI action", "reader=\(p.latest) sibling=\(p.sibling) pump=\(after[0]-before[0]) direct=\(after[1]-before[1])")
            // One evaluation per delivery: the first forced update of a body must not be followed by a second one.
            log.check(p.writer == 1, "self","one evaluation, no feedback loop", "runs=\(p.writer)")
            p.running = false
            p.model.x = 9
            DispatchQueue.main.asyncAfter(deadline: .now()+0.65) {
                log.check(p.latest == 9 && p.sibling == 9, "rearm","both updated", "writer=\(p.latest) sibling=\(p.sibling)")
                log.done()
            }
        }
    }
}

private func ccWorkerStats() -> [UInt] {
    var stats = [UInt](repeating: 0, count: 3)
    if let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_workers") {
        unsafeBitCast(p, to: (@convention(c) (UnsafeMutablePointer<UInt>) -> Void).self)(&stats)
    }
    return stats
}

private final class CCRenderRecord: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0, other = 0, last = -1, frames = 0
    func observe(_ value: Int, position: Double = 0) {
        lock.lock(); defer { lock.unlock() }
        calls += 1
        if !Thread.isMainThread { other += 1 }
        if position > 0.001 && position < 0.999 { frames += 1 }
        last = value
    }
    func snapshot() -> (Int, Int, Int, Int) {
        lock.lock(); defer { lock.unlock() }
        return (calls,other,last,frames)
    }
}
@available(iOS 17.0, *)
private struct CCReadPath: Shape {
    let m: CCTModel
    let meter: CCRenderRecord
    var animatableData: Double
    nonisolated var layoutDirectionBehavior: SwiftUI.LayoutDirectionBehavior { .fixed }
    func path(in rect: CGRect) -> Path {
        meter.observe(m.x, position: animatableData)
        return Path(ellipseIn: rect.insetBy(dx: CGFloat(animatableData)*6, dy: 3))
    }
}
private struct CCExplicit: AnimatableModifier {
    let meter: CCRenderRecord
    var animatableData: Double
    func body(content: Content) -> some View {
        meter.observe(animatableData >= 1 ? 1 : 0, position: animatableData)
        return content.opacity(0.4 + animatableData * 0.5)
    }
}
@available(iOS 17.0, *)
private struct CCAnimationCase: View {
    let m: CCTModel
    let meter: CCRenderRecord
    @State private var flag = false
    var body: some View {
        Rectangle().modifier(CCExplicit(meter:meter, animatableData: Double(m.x))).padding(flag ? 2 : 1)
    }
}
@available(iOS 17.0, *)
private struct CCRenderCase: View {
    let a: CCTModel, b: CCTModel
    let canvas: CCRenderRecord, shape: CCRenderRecord
    @State private var animate = false
    var body: some View {
        VStack {
            Canvas(rendersAsynchronously: true) { c, _ in
                let x = a.x
                canvas.observe(x)
                c.draw(Text(verbatim: String(x)), at: CGPoint(x: 50, y: 20))
            }.frame(height: 80)
            CCReadPath(m:b, meter:shape, animatableData: animate ? 1 : 0)
                .fill(Color.blue).frame(width: 90, height: 90)
        }.onAppear {
            withAnimation(.linear(duration:1).repeatForever(autoreverses:true)) { animate = true }
        }
    }
}
@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_renderread")
public func cc_selftest_renderread() {
    let log = CCRoundLog("renderread", afterHost:true)
    let a = CCTModel(), b = CCTModel(), model = CCTModel()
    let canvas = CCRenderRecord(), shape = CCRenderRecord(), explicit = CCRenderRecord()
    let before = ccWorkerStats()
    _ = log.host(VStack {
        CCRenderCase(a:a,b:b,canvas:canvas,shape:shape)
        CCAnimationCase(m:model,meter:explicit).frame(height: 60)
        CCObsPumpView()
    }, staged:true, ready: { w in
        w.layoutIfNeeded()
        log.afterInitialLayout(in:w) {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.35) {
                a.x = 7; b.x = 4
                withAnimation(.linear(duration:0.7)) { model.x = 1 }
                DispatchQueue.main.asyncAfter(deadline: .now()+1.7) {
                    let c = canvas.snapshot(), s = shape.snapshot(), e = explicit.snapshot()
                    let counts = zip(ccWorkerStats(), before).map { Int($0.0) - Int($0.1) }
                    let recorded = c.1 + s.1
                    log.check(c.0 >= 2 && c.2 == 7,"canvas","updated","(calls,worker,last,frames)=\(c)")
                    log.check(s.0 > 1 && s.2 == 4 && s.3 > 1,"path","animated and updated","\(s)")
                    log.check(counts[0] >= recorded && counts[1] == counts[2] && (recorded == 0 || counts[2] > 0),
                              "worker", "all worker graph reads registered",
                              "draws=\(recorded) reads=\(counts[0]) owners=\(counts[1]) registered=\(counts[2])")
                    log.check(e.0 > 1 && e.2 == 1,"explicit","final target","\(e)")
                    log.done()
                }
            }
        }
    })
}
@available(iOS 17.0, *)
private struct CCSharedRead: View {
    let m: CCTModel
    let i: Int
    var body: some View {
        Color.blue.frame(height:1).opacity(Double((m.x + i) % 10) / 10)
    }
}
@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_walk")
public func cc_selftest_walk() {
    let log = CCRoundLog("walk", afterHost:true), m = CCTModel()
    guard let raw = dlsym(UnsafeMutableRawPointer(bitPattern:-2), "_cc_obs_test_metrics") else {
        log.check(false,"metrics","available","missing"); log.done(); return
    }
    let metrics = unsafeBitCast(raw, to:(@convention(c) (UnsafeMutablePointer<UInt>?) -> Void).self)
    metrics(nil)
    guard let w = log.host(VStack(spacing:0) {
        ForEach(0..<240) { i in CCSharedRead(m:m,i:i) }
        CCObsPumpView()
    }) else { return }
    log.afterInitialLayout(in:w) {
        for i in 1...60 { DispatchQueue.main.asyncAfter(deadline:.now()+Double(i)/30) { m.x = i } }
        DispatchQueue.main.asyncAfter(deadline:.now()+3) {
            var values = [UInt](repeating:0,count:4)
            metrics(&values)
            let mean = values[2] / max(1,values[1])
            log.check(values[0] >= 200 && values[1] >= 5 && m.x == 60, "load","240 shared readers",
                      "peak=\(values[0]) walks=\(values[1]) mean_ns=\(mean) max_ns=\(values[3])")
            log.done()
        }
    }
}
@MainActor @_cdecl("cc_selftest_obsdiag")
public func cc_selftest_obsdiag() {
    let log = CCRoundLog("obsdiag")
    if let fn = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "cc_obs_test_layout_warning") {
        let test = unsafeBitCast(fn, to: (@convention(c) () -> Void).self)
        test(); test()
    }
    let text = ccObservationLog()
    for marker in ["obs resolve ", "obs stats launch", "obs layout dynamic=1 supported=0"] {
        let count = text.components(separatedBy:marker).count - 1
        log.check(count == 1, "logged", "once", "\(marker) count=\(count)")
    }
    log.done()
}
@MainActor @_cdecl("cc_selftest_obsswitch")
public func cc_selftest_obsswitch() {
    let log = CCRoundLog("obsswitch")
    let text = ccObservationLog()
    let parts = ["GPTCompat16ObsDyn","GPTCompat16ObsUnmask","GPTCompat16ObsPump"]
    let disabled = parts.allSatisfy { (Bundle.main.object(forInfoDictionaryKey:$0) as? NSNumber)?.intValue == 0 }
    log.check(disabled, "plist", "mixed boolean and integer zero", "disabled=\(disabled)")
    log.check(text.contains("dyn_mode=0 unmask=0 pump=0"),"options","three switches off", "matched=\(text.contains("dyn_mode=0 unmask=0 pump=0"))")
    log.done()
}
#endif
