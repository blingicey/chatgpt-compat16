#if targetEnvironment(simulator)
import UIKit
import SwiftUI

// A separate model and view for each read site. A label invalidating its
// enclosing body must not accidentally make a sibling test appear to pass.
@available(iOS 17.0, *)
private final class CCReadProbe {
    let name: String
    let model = CCTModel()
    private let lock = NSLock()
    private var last = -1, count = 0, rule = "unseen"
    private static let current = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_rule")
        .map { unsafeBitCast($0, to: (@convention(c) () -> UnsafeRawPointer?).self) }

    init(_ name: String) { self.name = name }
    func read() -> Int {
        let x = model.x
        lock.lock()
        if count == 0 {
            if let p = Self.current?() {
                rule = String(_typeName(unsafeBitCast(p, to: Any.Type.self), qualified: true).prefix(150))
            } else {
                rule = Thread.isMainThread ? "none" : "off-main"
            }
        }
        count += 1
        last = x
        lock.unlock()
        return x
    }
    func text() -> Text { Text(verbatim: "\(name) \(read())") }
    func snapshot() -> (Int, Int, String) {
        lock.lock(); defer { lock.unlock() }
        return (last, count, rule)
    }
    @MainActor func check(_ log: CCRoundLog, _ id: String, _ expected: Int) {
        let (value, runs, owner) = snapshot()
        log.check(value == expected, "\(id).\(name)", "\(expected)", "x=\(value) runs=\(runs) rule=\(owner)")
    }
}

@available(iOS 17.0, *)
private struct CCReadModifier: ViewModifier {
    let probe: CCReadProbe
    @State private var flag = false
    func body(content: Content) -> some View {
        content.overlay(probe.text().opacity(flag ? 0.5 : 1))
    }
}

@available(iOS 17.0, *)
private struct CCReadUIKit: UIViewRepresentable {
    let probe: CCReadProbe
    func makeUIView(context: Context) -> UILabel { UILabel() }
    func updateUIView(_ ui: UILabel, context: Context) { ui.text = "\(probe.read())" }
}

@available(iOS 17.0, *)
private struct CCReadCase: View {
    let probe: CCReadProbe
    @ViewBuilder var body: some View {
        switch probe.name {
        case "foreach":
            ForEach(0..<1, id: \.self) { _ in probe.text() }
        case "lazy":
            ScrollView { LazyVStack { ForEach(0..<1, id: \.self) { _ in probe.text() } } }
        case "geometry":
            GeometryReader { _ in probe.text() }
        case "modifier":
            Color.clear.modifier(CCReadModifier(probe: probe))
        case "button":
            Button(action: {}) { probe.text() }
        case "list":
            List(0..<1, id: \.self) { _ in probe.text() }.listStyle(.plain)
        case "timeline":
            TimelineView(.explicit([Date.distantPast])) { _ in probe.text() }
        case "canvas":
            Canvas(rendersAsynchronously: false) { context, _ in
                context.draw(probe.text(), at: CGPoint(x: 100, y: 15))
            }
        default:
            CCReadUIKit(probe: probe)
        }
    }
}

@available(iOS 17.0, *)
private final class CCReadSuite: ObservableObject {
    let rows = ["foreach", "lazy", "geometry", "modifier", "button", "list", "timeline", "canvas", "uikit"].map(CCReadProbe.init)
    let task = CCReadProbe("task"), change = CCReadProbe("change")
    let sheet = CCReadProbe("sheet"), nav = CCReadProbe("destination")
    @Published var trigger = 0
    @Published var present = false
    @Published var navigate = false
}

@available(iOS 17.0, *)
private struct CCReadRoot: View {
    @ObservedObject var suite: CCReadSuite
    var body: some View {
        NavigationStack {
            VStack(spacing: 1) {
                ForEach(suite.rows, id: \.name) { row in
                    CCReadCase(probe: row).frame(height: row.name == "list" ? 100 : 40)
                }
                CCObsPumpView()
            }
            .task(id: suite.trigger) { _ = suite.task.read() }
            .onChange(of: suite.trigger, perform: { _ in _ = suite.change.read() })
            .navigationDestination(isPresented: $suite.navigate) { suite.nav.text() }
        }
    }
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_obs")
public func cc_selftest_obs() {
    let log = CCRoundLog("obs"), suite = CCReadSuite()
    let throttle = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_throttle")
        .map { unsafeBitCast($0, to: (@convention(c) () -> Int32).self)() } ?? 0
    log.check(throttle == 1, "cooldown", "temporary, isolated", "ok=\(throttle)")
    let before = ccObsTestStats()
    guard log.host(CCReadRoot(suite: suite)) != nil else { return }
    let steps: [(Double, () -> Void)] = [
        (0.65, {
            suite.trigger = 1
        }),
        (1.1, {
            for row in suite.rows + [suite.task, suite.change] {
                row.check(log, "initial", 0)
                row.model.x = 1
            }
        }),
        (1.7, {
            for row in suite.rows {
                row.check(log, "update", 1)
                row.model.x = 2
            }
            // Actions are not view builders. They should only read a new
            // value when their own trigger changes.
            suite.task.check(log, "idle", 0)
            suite.change.check(log, "idle", 0)
        }),
        (2.3, {
            for row in suite.rows { row.check(log, "repeat", 2) }
            suite.trigger = 2
        }),
        (2.8, {
            suite.task.check(log, "trigger", 1)
            suite.change.check(log, "trigger", 1)
        }),
        (3.25, { suite.navigate = true }),
        (4.65, {
            suite.nav.check(log, "initial", 0)
            suite.nav.model.x = 4
        }),
        (5.8, {
            suite.nav.check(log, "update", 4)
            let after = ccObsTestStats()
            log.check(after[4] == before[4], "root", "no root reads", "\(after[4] - before[4])")
            log.done()
        })
    ]
    for (t, step) in steps {
        DispatchQueue.main.asyncAfter(deadline: .now() + t) { step() }
    }
}

// Give UIKit's first sheet presentation its own window and time slot.
// Verify that a real presentation appeared before testing the read.
@available(iOS 17.0, *)
private struct CCReadSheet: View {
    @ObservedObject var suite: CCReadSuite
    var body: some View {
        Text("Sheet probe")
            .background(CCObsPumpView())
            .sheet(isPresented: $suite.present) { suite.sheet.text() }
    }
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_obssheet")
public func cc_selftest_obssheet() {
    let log = CCRoundLog("obssheet"), suite = CCReadSuite()
    guard let window = log.host(CCReadSheet(suite: suite)) else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { suite.present = true }
    DispatchQueue.main.asyncAfter(deadline: .now() + 4.6) {
        let presented = window.rootViewController?.presentedViewController != nil
        log.check(presented, "presentation", "sheet on screen", "\(presented)")
        suite.sheet.check(log, "initial", 0)
        suite.sheet.model.x = 3
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
        suite.sheet.check(log, "update", 3)
        suite.present = false
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 7) { log.done() }
}
#endif
