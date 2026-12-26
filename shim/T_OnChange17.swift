import SwiftUI
import UIKit
import Combine

#if targetEnvironment(simulator)
// onChange(of:initial:_:) as iOS 17 documents it, checked against the stand-in on iOS 16:
//  - "the new version of the closure will be called, so any captured values will have their values from the
//    time that the observed value has its new value" (iOS 16's onChange(of:perform:) calls the previous one);
//  - initial: "whether the action should be run when this view initially appears", old == new == that value;
//  - one call per change with (old, new); several writes in one transaction are one change; no call when the
//    value is the same after the transaction or when something else changed.
// The second half is shaped like a screen with a focus flag: three closures that write the flag or a flag
// derived from it, with plain view properties as their input.

private final class OC17Driver: ObservableObject {
    @Published var a = 0
    @Published var tag = "t0"
    @Published var noise = 0
    @Published var flag = false
}

private final class OC17Rec {
    var bodies = 0
    var order: [String] = []
    var pairs: [String] = []        // two-parameter closure, initial: false
    var initPairs: [String] = []    // two-parameter closure, initial: true
    var zero: [String] = []         // no-parameter closure, initial: false
    var zeroInit: [String] = []     // no-parameter closure, initial: true
    var atLayout = -1
}

private struct OC17Leaf: View {
    let a: Int
    let tag: String
    let flag: Bool
    let noise: Int
    let rec: OC17Rec
    var body: some View {
        rec.bodies += 1
        if rec.order.count < 12 { rec.order.append("body") }
        return Color.clear.frame(width: 4, height: 4)
            .onChange(of: a) { old, new in rec.pairs.append("\(old)>\(new)@\(tag)/a\(a)") }
            .onChange(of: a, initial: true) { old, new in
                if rec.order.count < 12 { rec.order.append("initial2") }
                rec.initPairs.append("\(old)>\(new)/a\(a)")
            }
            .onChange(of: flag) { rec.zero.append("\(flag)") }
            .onChange(of: flag, initial: true) {
                if rec.order.count < 12 { rec.order.append("initial0") }
                rec.zeroInit.append("\(flag)")
            }
            .onAppear { if rec.order.count < 12 { rec.order.append("appear") } }
    }
}

private struct OC17LeafHost: View {
    @ObservedObject var d: OC17Driver
    let rec: OC17Rec
    var body: some View { OC17Leaf(a: d.a, tag: d.tag, flag: d.flag, noise: d.noise, rec: rec) }
}

private final class OC17Screen: ObservableObject {
    @Published var focus = false
    @Published var composing = true     // the initial call has to bring this in line with focus
    @Published var keyboard = false
    @Published var dismissing = false
    var aRuns = 0, bRuns = 0, cRuns = 0
    var state: String { "focus=\(focus) composing=\(composing) a=\(aRuns) b=\(bRuns) c=\(cRuns)" }
}

// Closures without parameters: everything they know comes from the view value they were made in.
private struct OC17Plain: View {
    @Binding var focus: Bool
    @Binding var composing: Bool
    let focused: Bool
    let keyboard: Bool
    let dismissing: Bool
    let m: OC17Screen
    var body: some View {
        Color.clear.frame(width: 4, height: 4)
            .onChange(of: focused, initial: true) { m.aRuns += 1; composing = focused }
            .onChange(of: keyboard) { m.bRuns += 1; if !keyboard { focus = false } }
            .onChange(of: dismissing) { m.cRuns += 1; if dismissing { focus = false } }
    }
}

// The same screen with closures that use the values handed to them.
private struct OC17Param: View {
    @Binding var focus: Bool
    @Binding var composing: Bool
    let focused: Bool
    let keyboard: Bool
    let dismissing: Bool
    let m: OC17Screen
    var body: some View {
        Color.clear.frame(width: 4, height: 4)
            .onChange(of: focused, initial: true) { _, new in m.aRuns += 1; composing = new }
            .onChange(of: keyboard) { _, new in m.bRuns += 1; if !new { focus = false } }
            .onChange(of: dismissing) { _, new in m.cRuns += 1; if new { focus = false } }
    }
}

private struct OC17ScreenHost: View {
    @ObservedObject var m: OC17Screen
    let plain: Bool
    var body: some View {
        if plain {
            OC17Plain(focus: $m.focus, composing: $m.composing, focused: m.focus, keyboard: m.keyboard,
                      dismissing: m.dismissing, m: m)
        } else {
            OC17Param(focus: $m.focus, composing: $m.composing, focused: m.focus, keyboard: m.keyboard,
                      dismissing: m.dismissing, m: m)
        }
    }
}

@MainActor @_cdecl("cc_selftest_onchange17")
public func cc_selftest_onchange17() {
    let log = CCRoundLog("onchange17")
    let d = OC17Driver(), rec = OC17Rec()
    let plain = OC17Screen(), param = OC17Screen()
    let root = VStack(spacing: 0) {
        OC17LeafHost(d: d, rec: rec)
        OC17ScreenHost(m: plain, plain: true)
        OC17ScreenHost(m: param, plain: false)
    }
    guard log.host(root, ready: { w in
        w.layoutIfNeeded()
        rec.atLayout = rec.initPairs.count + rec.zeroInit.count
    }) != nil else { return }

    var steps: [(change: () -> Void, check: () -> Void)] = []
    func step(_ change: @escaping () -> Void, _ check: @escaping () -> Void) { steps.append((change, check)) }
    func run(_ i: Int) {
        guard i < steps.count else { log.done(); return }
        steps[i].change()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            steps[i].check()
            run(i + 1)
        }
    }
    func both(_ id: String, _ expected: String, _ ok: @escaping (OC17Screen) -> Bool) {
        log.check(ok(plain), "screen.plain.\(id)", expected, plain.state)
        log.check(ok(param), "screen.param.\(id)", expected, param.state)
    }
    var bodies = 0

    // First appearance.
    step({}, {
        log.check(rec.pairs.isEmpty && rec.zero.isEmpty, "initial.off", "no call without initial",
                  "two=\(rec.pairs) zero=\(rec.zero)")
        log.check(rec.initPairs == ["0>0/a0"], "initial.two", "one call, old == new == 0",
                  "\(rec.initPairs) atLayout=\(rec.atLayout) order=\(rec.order.joined(separator: ","))")
        log.check(rec.zeroInit == ["false"], "initial.zero", "one call", "\(rec.zeroInit)")
        both("initial", "composing=false a=1") { !$0.composing && !$0.focus && $0.aRuns == 1 && $0.bRuns == 0 && $0.cRuns == 0 }
    })
    // One change: one call, old and new, and the closure of the view value that has the new value.
    step({ d.a = 1 }, {
        log.check(rec.pairs.count == 1 && rec.initPairs.count == 2, "once", "one call per closure",
                  "two=\(rec.pairs.count) initial=\(rec.initPairs.count)")
        log.check(rec.pairs.last?.hasPrefix("0>1@") == true && rec.initPairs.last?.hasPrefix("0>1/") == true,
                  "oldnew", "0>1", "\(rec.pairs) \(rec.initPairs)")
        log.check(rec.pairs.last == "0>1@t0/a1" && rec.initPairs.last == "0>1/a1", "latest.two",
                  "closure sees a=1", "\(rec.pairs) \(rec.initPairs)")
    })
    // The observed value and another plain property change in the same update.
    step({ d.a = 5; d.tag = "t1" }, {
        log.check(rec.pairs.count == 2 && rec.pairs.last == "1>5@t1/a5", "latest.pair", "1>5@t1/a5", "\(rec.pairs)")
    })
    // Three writes in one transaction are one change from the value before to the value after.
    step({ d.a = 6; d.a = 7; d.a = 8 }, {
        log.check(rec.pairs.count == 3 && rec.pairs.last?.hasPrefix("5>8@") == true, "coalesce", "one call 5>8",
                  "\(rec.pairs)")
    })
    // Changed and changed back inside one transaction: nothing changed.
    step({ d.a = 9; d.a = 8 }, {
        log.check(rec.pairs.count == 3 && rec.initPairs.count == 4, "revert", "no call",
                  "two=\(rec.pairs.count) initial=\(rec.initPairs.count)")
        bodies = rec.bodies
    })
    // The view is evaluated again with the same observed values.
    step({ d.noise += 1 }, {
        log.check(rec.bodies > bodies && rec.pairs.count == 3 && rec.initPairs.count == 4 && rec.zero.isEmpty
                  && rec.zeroInit.count == 1, "unchanged", "body ran, no call",
                  "bodies=\(rec.bodies - bodies) two=\(rec.pairs.count) initial=\(rec.initPairs.count) zero=\(rec.zero.count) zeroInitial=\(rec.zeroInit.count)")
    })
    // Only a captured property changes, then the observed value.
    step({ d.tag = "t2" }, {
        log.check(rec.pairs.count == 3, "capture.only", "no call", "\(rec.pairs.count)")
    })
    step({ d.a = 10 }, {
        log.check(rec.pairs.count == 4 && rec.pairs.last == "8>10@t2/a10", "latest.later", "8>10@t2/a10", "\(rec.pairs)")
    })
    // No-parameter closures read the observed value from their own view value.
    step({ d.flag = true }, {
        log.check(rec.zero == ["true"], "latest.zero", "[true]", "\(rec.zero)")
        log.check(rec.zeroInit == ["false", "true"], "latest.zeroinitial", "[false, true]", "\(rec.zeroInit)")
    })
    step({ d.flag = false }, {
        log.check(rec.zero == ["true", "false"], "latest.zero2", "[true, false]", "\(rec.zero)")
    })

    // Screen: an outside write of focus = true has to stay.
    step({ plain.focus = true; param.focus = true }, {
        both("focus", "focus=true composing=true a=2 b=0 c=0") {
            $0.focus && $0.composing && $0.aRuns == 2 && $0.bRuns == 0 && $0.cRuns == 0
        }
    })
    // The flag watched by the second closure becomes true (it clears focus only when it becomes false).
    step({ plain.keyboard = true; param.keyboard = true }, {
        both("keyboard", "focus=true b=1") { $0.focus && $0.composing && $0.bRuns == 1 && $0.cRuns == 0 }
    })
    step({ plain.focus = true; param.focus = true }, {})
    // The flag watched by the third closure becomes true: focus is cleared, the first closure follows.
    step({ plain.dismissing = true; param.dismissing = true }, {
        both("dismiss", "focus=false composing=false c=1") { !$0.focus && !$0.composing && $0.cRuns == 1 }
    })
    // It becomes false again while focus is requested in the same update.
    step({ for m in [plain, param] { m.dismissing = false; m.focus = true } }, {
        both("refocus", "focus=true composing=true c=2") { $0.focus && $0.composing && $0.cRuns == 2 }
    })
    // The second flag becomes false: focus is cleared.
    step({ plain.keyboard = false; param.keyboard = false }, {
        both("hide", "focus=false composing=false b=2") { !$0.focus && !$0.composing && $0.bRuns == 2 }
    })
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { run(0) }
}
#endif
