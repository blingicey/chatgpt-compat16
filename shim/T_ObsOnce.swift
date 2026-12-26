#if targetEnvironment(simulator)
import UIKit
import SwiftUI

// The first forced update of a rule (vendor/Observation/obs_support.c, force_body, fresh path) is taken as
// "the body ran with the new value" as soon as any read was registered for that attribute during the update.
// A read can also come from the rule's dynamic-property update (the getter of a Binding(get:set:) over an
// observable, a LazyState location), before the rule decides whether to evaluate the body or updateUIView.
// These cases check the result only: after a write made outside any update the innermost reader must have
// been evaluated with the new value, for the first write (fresh path) and for the following ones.

@available(iOS 17.0, *)
private final class CCOnceModel: Observable {
    let reg = ObservationRegistrar()
    private var _x = 0, _y = 0, _on = false
    // All three setters skip equal values, like the setters the @Observable macro generates for the app.
    var x: Int {
        get { reg.access(self, keyPath: \.x); return _x }
        set { guard newValue != _x else { return }; reg.withMutation(of: self, keyPath: \.x) { _x = newValue } }
    }
    var y: Int {
        get { reg.access(self, keyPath: \.y); return _y }
        set { guard newValue != _y else { return }; reg.withMutation(of: self, keyPath: \.y) { _y = newValue } }
    }
    var on: Bool {
        get { reg.access(self, keyPath: \.on); return _on }
        set { guard newValue != _on else { return }; reg.withMutation(of: self, keyPath: \.on) { _on = newValue } }
    }
}

@available(iOS 17.0, *)
private final class CCOnceProbe {
    var seen: [String: Int] = [:]               // last value the innermost reader of a case was evaluated with
    var runs: [String: Int] = [:]               // its evaluations
    var setters: [String: (Int) -> Void] = [:]
    var models: [String: CCOnceModel] = [:]
    var cost: UInt32 = 0
    var slowLatest = -1
    var up = 0, down = 0
    let slow = CCTModel()
    func model(_ name: String) -> CCOnceModel {
        if let m = models[name] { return m }
        let m = CCOnceModel(); models[name] = m
        return m
    }
    func note(_ name: String, _ value: Int) { seen[name] = value; runs[name, default: 0] += 1 }
}

// MARK: readers

@available(iOS 17.0, *)
private struct CCOncePlain: View {              // a body reading the observable itself
    let p: CCOnceProbe, name: String, m: CCOnceModel
    var body: some View {
        let x = m.x
        p.note(name, x)
        return Text("plain \(x)")
    }
}
@available(iOS 17.0, *)
private struct CCOnceLeaf: View {               // a body that only sees a Binding
    let p: CCOnceProbe, name: String
    @Binding var v: Int
    var body: some View {
        p.note(name, v)
        return Text("leaf \(v)")
    }
}
@available(iOS 17.0, *)
private struct CCOnceBind: View {               // Binding(get:set:) over the observable, made here, read by the child
    let p: CCOnceProbe, name: String, m: CCOnceModel
    var body: some View {
        CCOnceLeaf(p: p, name: name, v: Binding(get: { m.x }, set: { m.x = $0 }))
    }
}
@available(iOS 17.0, *)
private struct CCOnceMid: View {                // hands the binding on, reads another property itself
    let p: CCOnceProbe, name: String, m: CCOnceModel
    @Binding var v: Int
    var body: some View {
        let y = m.y
        p.note(name + ".mid", y)
        return CCOnceLeaf(p: p, name: name, v: $v)
    }
}
@available(iOS 17.0, *)
private struct CCOnceBind3: View {
    let p: CCOnceProbe, name: String, m: CCOnceModel
    var body: some View {
        CCOnceMid(p: p, name: name, m: m, v: Binding(get: { m.x }, set: { m.x = $0 }))
    }
}
// A Binding field over one property (its getter runs in the rule's dynamic-property update) and a body that
// reads another property directly: only the second one is written.
@available(iOS 17.0, *)
private struct CCOnceMixedLeaf: View {
    let p: CCOnceProbe, name: String, m: CCOnceModel, readsBinding: Bool
    @Binding var on: Bool
    var body: some View {
        let flag = readsBinding ? on : false
        let y = m.y
        p.note(name, y)
        return Text("mixed \(y) \(flag ? 1 : 0)")
    }
}
@available(iOS 17.0, *)
private struct CCOnceMixed: View {
    let p: CCOnceProbe, name: String, m: CCOnceModel, readsBinding: Bool
    var body: some View {
        CCOnceMixedLeaf(p: p, name: name, m: m, readsBinding: readsBinding, on: Binding(get: { m.on }, set: { m.on = $0 }))
    }
}
// UIViewRepresentable children: the binding is read in updateUIView only.
@available(iOS 17.0, *)
private struct CCOnceRep: UIViewRepresentable {
    let p: CCOnceProbe, name: String
    @Binding var v: Int
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) { p.note(name, v) }
}
@available(iOS 17.0, *)
private struct CCOnceFlagRep: UIViewRepresentable {
    let p: CCOnceProbe, name: String
    @Binding var on: Bool
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) { p.note(name, on ? 1 : 0) }
}
@available(iOS 17.0, *)
private struct CCOnceMixedRep: UIViewRepresentable {   // binding over one property, direct read of another
    let p: CCOnceProbe, name: String, m: CCOnceModel
    @Binding var on: Bool
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) { _ = on; p.note(name, m.y) }
}
@available(iOS 17.0, *)
private struct CCOnceRepHost: View {
    let p: CCOnceProbe, name: String, m: CCOnceModel
    var body: some View {
        CCOnceRep(p: p, name: name, v: Binding(get: { m.x }, set: { m.x = $0 })).frame(width: 8, height: 2)
    }
}
@available(iOS 17.0, *)
private struct CCOnceMixedRepHost: View {
    let p: CCOnceProbe, name: String, m: CCOnceModel
    var body: some View {
        CCOnceMixedRep(p: p, name: name, m: m, on: Binding(get: { m.on }, set: { m.on = $0 })).frame(width: 8, height: 2)
    }
}
private func ccOnceAnimated<V: View>(_ view: V) -> some View {
    view.animation(.default) { (content: CCPlaceholderContentView<V>) in content }
}
private func ccOnceTransacted<V: View>(_ view: V) -> some View {
    view.transaction({ _ in }) { (content: CCPlaceholderContentView<V>) in content }
}
@available(iOS 17.0, *)
private struct CCOnceWrapped: View {            // the representable inside the compat animation / transaction wrappers
    let p: CCOnceProbe, name: String, m: CCOnceModel
    var body: some View {
        ccOnceTransacted(ccOnceAnimated(
            CCOnceRep(p: p, name: name, v: Binding(get: { m.x }, set: { m.x = $0 })).frame(width: 8, height: 2)))
    }
}
// The shape of the Codex composer: a Bool in an observable whose setter skips equal values, a Binding(get:set:)
// handed down three levels, an always mounted representable inside the two wrappers next to a placeholder.
@available(iOS 17.0, *)
private struct CCOnceInput: View {
    let p: CCOnceProbe, name: String
    @Binding var isFocused: Bool
    var body: some View {
        ZStack {
            if !isFocused { Text("placeholder") }
            ccOnceTransacted(ccOnceAnimated(
                CCOnceFlagRep(p: p, name: name, on: $isFocused).frame(width: 8, height: 2).clipped().accessibilityHidden(true)))
        }
    }
}
@available(iOS 17.0, *)
private struct CCOnceBars: View {
    let p: CCOnceProbe, name: String
    @Binding var isFocused: Bool
    var body: some View { CCOnceInput(p: p, name: name, isFocused: $isFocused) }
}
@available(iOS 17.0, *)
private struct CCOnceThread: View {
    let p: CCOnceProbe, name: String
    @Binding var isFocused: Bool
    var body: some View { CCOnceBars(p: p, name: name, isFocused: $isFocused) }
}
@available(iOS 17.0, *)
private struct CCOnceChain: View {
    let p: CCOnceProbe, name: String, m: CCOnceModel
    var body: some View {
        CCOnceThread(p: p, name: name, isFocused: Binding(get: { m.on }, set: { m.on = $0 }))
    }
}
@available(iOS 17.0, *)
private struct CCOnceLazy: View {               // a LazyState location, read by the child through its binding
    let p: CCOnceProbe, name: String
    @CCLazyState var v = 0
    var body: some View {
        let b = $v
        p.setters[name] = { b.wrappedValue = $0 }
        return CCOnceLeaf(p: p, name: name, v: b)
    }
}
@available(iOS 17.0, *)
private struct CCOnceLazyRepHost: View {
    let p: CCOnceProbe, name: String
    @CCLazyState var v = 0
    var body: some View {
        let b = $v
        p.setters[name] = { b.wrappedValue = $0 }
        return CCOnceRep(p: p, name: name, v: b).frame(width: 8, height: 2)
    }
}
@available(iOS 17.0, *)
private struct CCOnceSlow: View {
    let p: CCOnceProbe
    var body: some View {
        let x = p.slow.x
        if p.cost > 0 { usleep(p.cost) }
        p.slowLatest = x
        return Text("slow \(x)")
    }
}

// MARK: cases

@available(iOS 17.0, *)
private struct CCOnceCase {
    let name: String
    let view: AnyView
    let write: (Int) -> Void                    // step 1, 2, 3
    let expect: (Int) -> Int
}

private func ccOnceStats() -> [UInt] {
    var values = [UInt](repeating: 0, count: 8)
    if let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_pressure") {
        unsafeBitCast(p, to: (@convention(c) (UnsafeMutablePointer<UInt>) -> Void).self)(&values)
    }
    return values
}

@available(iOS 17.0, *)
@MainActor private func ccOnceCases(_ p: CCOnceProbe, _ prefix: String, all: Bool) -> [CCOnceCase] {
    var cases: [CCOnceCase] = []
    func value(_ step: Int) -> Int { step * 101 }
    func x(_ short: String, _ make: (String, CCOnceModel) -> AnyView) {
        let name = prefix + short, m = p.model(name)
        cases.append(CCOnceCase(name: name, view: make(name, m), write: { m.x = value($0) }, expect: value))
    }
    func y(_ short: String, _ make: (String, CCOnceModel) -> AnyView) {
        let name = prefix + short, m = p.model(name)
        cases.append(CCOnceCase(name: name, view: make(name, m), write: { m.y = value($0) }, expect: value))
    }
    x("plain") { AnyView(CCOncePlain(p: p, name: $0, m: $1)) }
    x("bind") { AnyView(CCOnceBind(p: p, name: $0, m: $1)) }
    x("rep") { AnyView(CCOnceRepHost(p: p, name: $0, m: $1)) }
    y("mixed") { AnyView(CCOnceMixed(p: p, name: $0, m: $1, readsBinding: false)) }
    x("wrapped") { AnyView(CCOnceWrapped(p: p, name: $0, m: $1)) }
    // Bool with a setter that skips equal values: step 1 true; step 2 true again (no mutation), then false;
    // step 3 false again, then true.
    do {
        let name = prefix + "chain", m = p.model(name)
        cases.append(CCOnceCase(name: name, view: AnyView(CCOnceChain(p: p, name: name, m: m)), write: { step in
            switch step {
            case 1: m.on = true
            case 2: m.on = true; m.on = false
            default: m.on = false; m.on = true
            }
        }, expect: { $0 == 2 ? 0 : 1 }))
    }
    guard all else { return cases }
    x("bind3") { AnyView(CCOnceBind3(p: p, name: $0, m: $1)) }
    y("mixedread") { AnyView(CCOnceMixed(p: p, name: $0, m: $1, readsBinding: true)) }
    y("mixedrep") { AnyView(CCOnceMixedRepHost(p: p, name: $0, m: $1)) }
    for (short, rep) in [("lazy", false), ("lazyrep", true)] {
        let name = prefix + short
        cases.append(CCOnceCase(name: name,
                                view: rep ? AnyView(CCOnceLazyRepHost(p: p, name: name)) : AnyView(CCOnceLazy(p: p, name: name)),
                                write: { p.setters[name]?(value($0)) }, expect: value))
    }
    // First write right after mount: one main-queue turn after the view appeared, outside any update.
    // Step 1 writes nothing more, so the value of that early write is what step 1 has to find.
    func early(_ short: String, _ make: (String, CCOnceModel) -> AnyView) {
        let name = prefix + short, m = p.model(name)
        let view = make(name, m).onAppear { DispatchQueue.main.async { m.x = 11 } }
        cases.append(CCOnceCase(name: name, view: AnyView(view), write: { if $0 > 1 { m.x = value($0) } },
                                expect: { $0 == 1 ? 11 : value($0) }))
    }
    early("early.plain") { AnyView(CCOncePlain(p: p, name: $0, m: $1)) }
    early("early.bind") { AnyView(CCOnceBind(p: p, name: $0, m: $1)) }
    early("early.rep") { AnyView(CCOnceRepHost(p: p, name: $0, m: $1)) }
    return cases
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_obsonce")
public func cc_selftest_obsonce() {
    let log = CCRoundLog("obsonce", afterHost: true), p = CCOnceProbe()
    let cases = ccOnceCases(p, "", all: true)
    let held = ccOnceCases(p, "hold.", all: false)     // not written before the back-pressure phase
    // Binding(get:set:) can call get eagerly. Construct it *outside* any body,
    // so rebuilding a parent that read the getter can't rescue the child.
    // As in rootloop, a standalone UIKit host needs its first SwiftUI graph
    // before any registrar access, including Binding's eager call to get.
    let graph = UIHostingController(rootView: Color.clear)
    graph.loadViewIfNeeded()
    let isolated = CCOnceModel()
    let only = withExtendedLifetime(graph) {
        CCOnceFlagRep(p: p, name: "only", on: Binding(get: { isolated.on }, set: { isolated.on = $0 }))
    }
    guard let window = log.host(VStack(spacing: 0) {
        only.frame(width: 8, height: 2)
        ForEach(0..<cases.count, id: \.self) { cases[$0].view }
        ForEach(0..<held.count, id: \.self) { held[$0].view }
        CCOnceSlow(p: p)
        CCObsPumpView()
    }) else { return }
    func after(_ seconds: Double, _ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: action)
    }
    func verify(_ list: [CCOnceCase], _ step: Int) {
        for c in list {
            let want = c.expect(step), got = p.seen[c.name] ?? -1
            log.check(got == want, "\(c.name).w\(step)", "the innermost reader was evaluated with \(want)",
                      "seen=\(got) evaluations=\(p.runs[c.name] ?? 0)")
        }
    }
    log.afterInitialLayout(in: window) {
        log.check(p.seen["only"] == 0, "only.mounted", "false read by updateUIView", "seen=\(p.seen["only"] ?? -1)")
        let start = ccOnceStats()
        let runs = p.runs["only"] ?? 0
        isolated.on = true
        after(0.4) {
            let end = ccOnceStats()
            let fresh = end[5] - start[5], once = end[6] - start[6]
            let calls = (p.runs["only"] ?? 0) - runs
            log.check(fresh == 1 && once == 1 && calls > 0 && p.seen["only"] == 1,
                      "only.first", "isolated first force reached updateUIView with true",
                      "first=\(fresh) once=\(once) calls=\(calls) seen=\(p.seen["only"] ?? -1)")
            runBatch()
        }
    }
    func runBatch() {
        let missing = (cases + held).filter { p.seen[$0.name] == nil }.map { $0.name }
        log.check(missing.isEmpty, "mounted", "every reader was evaluated once", "cases=\(cases.count + held.count) missing=\(missing)")
        let s0 = ccOnceStats()
        for c in cases { c.write(1) }
        after(0.5) {
            let s1 = ccOnceStats()
            verify(cases, 1)
            // The shortcut under test has to have been taken, otherwise the first step shows nothing about it.
            log.check(s1[6] > s0[6], "shortcut", "first forced updates taken as evaluated",
                      "first=\(s1[5] - s0[5]) once=\(s1[6] - s0[6])")
            for c in cases { c.write(2) }
            after(0.5) {
                verify(cases, 2)
                for c in cases { c.write(3) }
                after(0.5) {
                    let s3 = ccOnceStats()
                    verify(cases, 3)
                    // Back-pressure: 30 ms renders under writes that never pause; the first write of the
                    // fresh readers arrives while refreshes are being held.
                    p.cost = 30_000
                    let queue = DispatchQueue(label: "cc.once")
                    let worker = DispatchSource.makeTimerSource(queue: queue), main = DispatchSource.makeTimerSource(queue: .main)
                    worker.schedule(deadline: .now(), repeating: .milliseconds(3)); worker.setEventHandler { p.up += 1; p.slow.x = p.up }
                    main.schedule(deadline: .now(), repeating: .milliseconds(7)); main.setEventHandler { p.down -= 1; p.slow.x = p.down }
                    worker.resume(); main.resume()
                    after(0.35) { for c in held { c.write(1) } }
                    after(0.8) {
                        worker.cancel(); main.cancel()
                        queue.sync {}
                        p.slow.x = 777_777
                        after(0.6) {
                            let s4 = ccOnceStats()
                            log.check(s4[0] > s3[0] && s4[6] > s3[6], "hold.engaged", "refreshes were postponed, shortcut taken",
                                      "held=\(s4[0] - s3[0]) held_ms=\((s4[1] - s3[1]) / 1_000_000) first=\(s4[5] - s3[5]) once=\(s4[6] - s3[6]) slow=\(p.slowLatest)")
                            verify(held, 1)
                            p.cost = 0
                            for c in held { c.write(2) }
                            after(0.5) {
                                verify(held, 2)
                                for c in held { c.write(3) }
                                after(0.5) {
                                    verify(held, 3)
                                    log.done()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
#endif
