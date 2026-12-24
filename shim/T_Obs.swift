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
    @MainActor weak var rendered: UILabel?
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
    @MainActor func presented() -> CCReadPresented { CCReadPresented(probe: self, value: read()) }
    func snapshot() -> (Int, Int, String) {
        lock.lock(); defer { lock.unlock() }
        return (last, count, rule)
    }
    @MainActor func check(_ log: CCRoundLog, _ id: String, _ expected: Int) {
        let (value, runs, owner) = snapshot()
        log.check(value == expected, "\(id).\(name)", "\(expected)", "x=\(value) runs=\(runs) rule=\(owner)")
    }
    @MainActor func checkPresented(_ log: CCRoundLog, _ id: String, _ expected: Int) {
        check(log, id, expected)
        let text = rendered?.text ?? "unseen"
        var visible = false
        if let label = rendered, let window = label.window {
            visible = !window.isHidden && !label.isHidden && label.alpha > 0 &&
                label.convert(label.bounds, to: window).intersects(window.bounds)
        }
        log.check(visible && text == String(expected), "\(id).\(name).label",
                  "mounted \(expected)", "mounted=\(visible) text=\(text)")
    }
}

// The builder reads the model. A separate UILabel displays only the value
// passed in, so a discarded evaluation cannot masquerade as a UI refresh.
@available(iOS 17.0, *)
private struct CCReadPresented: UIViewRepresentable {
    let probe: CCReadProbe
    let value: Int
    func makeUIView(context: Context) -> UILabel { UILabel() }
    func updateUIView(_ label: UILabel, context: Context) {
        label.text = String(value)
        probe.rendered = label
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
        VStack(spacing: 1) {
            ForEach(suite.rows, id: \.name) { row in
                CCReadCase(probe: row).frame(height: row.name == "list" ? 100 : 40)
            }
            CCObsPumpView()
        }
        .task(id: suite.trigger) { _ = suite.task.read() }
        .onChange(of: suite.trigger, perform: { _ in _ = suite.change.read() })
    }
}

// The simulator may block its main thread for multiple seconds on the
// first layout. Queue only the next step so that overdue timers cannot
// issue two writes and check both results before the first graph drain.
// CCRoundLog's independent 7.7 s deadline still applies to every window.
@MainActor
func ccReadSteps(_ steps: [(Double, () -> Void)], index: Int = 0) {
    guard index < steps.count else { return }
    let (delay, step) = steps[index]
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        step()
        ccReadSteps(steps, index: index + 1)
    }
}

// Lookalike names and offsets must not be accepted as graph inputs.
private enum CCReadLookalike {
    struct Attribute<Value> { var raw: UInt32 }
    struct DynamicBody<Value> { var _container: Attribute<Value> }
    struct Canvas<Value> { var value: Value }
    struct CanvasDisplayList<Value> { var id: UInt32; var _view: Attribute<Canvas<Value>> }
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_obs")
public func cc_selftest_obs() {
    let log = CCRoundLog("obs"), suite = CCReadSuite()
    let unknown: [Any.Type] = [CCReadLookalike.DynamicBody<Int>.self, CCReadLookalike.CanvasDisplayList<Int>.self]
    let offsets = unknown.map { cc_dynbody_container_offset(unsafeBitCast($0, to: UnsafeRawPointer.self)) }
    log.check(offsets == [-1, -1], "layout.reject", "no eligible fields", "\(offsets)")
    let throttle = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_throttle")
        .map { unsafeBitCast($0, to: (@convention(c) () -> Int32).self)() } ?? 0
    log.check(throttle == 1, "cooldown", "temporary, isolated", "ok=\(throttle)")
    let before = ccObsTestStats()
    guard log.host(CCReadRoot(suite: suite)) != nil else { return }
    ccReadSteps([
        (0.5, {
            suite.trigger = 1
        }),
        (0.5, {
            for row in suite.rows + [suite.task, suite.change] {
                row.check(log, "initial", 0)
                row.model.x = 1
            }
        }),
        (0.6, {
            for row in suite.rows {
                row.check(log, "update", 1)
                row.model.x = 2
            }
            // Actions are not view builders. They should only read a new
            // value when their own trigger changes.
            suite.task.check(log, "idle", 0)
            suite.change.check(log, "idle", 0)
        }),
        (0.6, {
            for row in suite.rows { row.check(log, "repeat", 2) }
            suite.trigger = 2
        }),
        (0.5, {
            suite.task.check(log, "trigger", 1)
            suite.change.check(log, "trigger", 1)
            let after = ccObsTestStats()
            log.check(after[4] == before[4], "root", "no root reads", "\(after[4] - before[4])")
            log.done()
        })
    ])
}

@available(iOS 17.0, *)
private struct CCReadNavigation: View {
    @ObservedObject var suite: CCReadSuite
    var body: some View {
        NavigationStack {
            Text("Navigation probe")
                .background(CCObsPumpView())
                .navigationDestination(isPresented: $suite.navigate) { suite.nav.presented() }
        }
    }
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_obsnav")
public func cc_selftest_obsnav() {
    let log = CCRoundLog("obsnav"), suite = CCReadSuite()
    guard log.host(CCReadNavigation(suite: suite)) != nil else { return }
    ccReadSteps([
        (0.5, { suite.navigate = true }),
        (1.5, {
            suite.nav.checkPresented(log, "initial", 0)
            suite.nav.model.x = 4
        }),
        (0.7, {
            suite.nav.checkPresented(log, "update", 4)
            suite.nav.model.x = 5
        }),
        (0.7, {
            suite.nav.checkPresented(log, "repeat", 5)
            log.done()
        })
    ])
}

// Give UIKit's first sheet presentation its own window and time slot.
// Verify that a real presentation appeared before testing the read.
@available(iOS 17.0, *)
private struct CCReadSheet: View {
    @ObservedObject var suite: CCReadSuite
    var body: some View {
        Text("Sheet probe")
            .background(CCObsPumpView())
            .sheet(isPresented: $suite.present) { suite.sheet.presented() }
    }
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_obssheet")
public func cc_selftest_obssheet() {
    let log = CCRoundLog("obssheet"), suite = CCReadSuite()
    guard let window = log.host(CCReadSheet(suite: suite)) else { return }
    ccReadSteps([
        (0.4, { suite.present = true }),
        (2.4, {
            let presented = window.rootViewController?.presentedViewController != nil
            log.check(presented, "presentation", "sheet on screen", "\(presented)")
            suite.sheet.checkPresented(log, "initial", 0)
            suite.sheet.model.x = 3
        }),
        (0.8, {
            suite.sheet.checkPresented(log, "update", 3)
            suite.sheet.model.x = 4
        }),
        (0.8, {
            suite.sheet.checkPresented(log, "repeat", 4)
            suite.present = false
        }),
        (0.6, { log.done() })
    ])
}
#endif
