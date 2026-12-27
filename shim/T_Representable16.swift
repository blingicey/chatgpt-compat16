#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Models for the two representables never escape into a parent body read.
// A third, independent model intentionally exercises a body-read control.
@available(iOS 17.0, *)
@MainActor private final class CCRepProbe {
    let name: String
    var made = 0, updates = 0, removed = 0, late = 0, changes = 0
    weak var owner: UIView?
    init(_ name: String) { self.name = name }
    func attach(_ view: UIView) {
        made += 1
        owner = view
        view.tag = -1
    }
    func apply(_ value: Int, to view: UIView) {
        updates += 1
        guard view === owner else { late += 1; return }
        if view.tag != value {
            changes += 1
            view.tag = value
            view.invalidateIntrinsicContentSize()
        }
    }
    func detach(_ view: UIView) {
        removed += 1
        if view === owner { owner = nil }
    }
    func check(_ log: CCRoundLog, _ step: String, _ expected: Int) {
        let visible = owner?.window != nil && owner?.isHidden == false
        log.check(visible && owner?.tag == expected && late == 0,
                  "\(step).\(name)", "mounted version \(expected), no late update",
                  "visible=\(visible) version=\(owner?.tag ?? -1) updates=\(updates) changes=\(changes) late=\(late)")
    }
}

@available(iOS 17.0, *)
@MainActor private final class CCRepSuite: ObservableObject {
    @Published var slot = 0
    @Published var mounted = true
    let editors = [CCTModel(), CCTModel()]
    let pages = [CCTModel(), CCTModel()]
    let control = CCTModel()
    let editor = CCRepProbe("editor"), page = CCRepProbe("page"), label = CCRepProbe("body")
    var probes: [CCRepProbe] { [editor, page, label] }
    var bodies = 0
}

@available(iOS 17.0, *)
private struct CCRepEditor: UIViewRepresentable {
    let model: CCTModel
    let probe: CCRepProbe
    func makeCoordinator() -> CCRepProbe { probe }
    func makeUIView(context: Context) -> UITextView {
        let editor = UITextView()
        probe.attach(editor)
        return editor
    }
    func updateUIView(_ editor: UITextView, context: Context) {
        probe.apply(model.x, to: editor)
    }
    static func dismantleUIView(_ editor: UITextView, coordinator: CCRepProbe) {
        coordinator.detach(editor)
    }
}

@available(iOS 17.0, *)
private struct CCRepPage: UIViewControllerRepresentable {
    let model: CCTModel
    let probe: CCRepProbe
    func makeCoordinator() -> CCRepProbe { probe }
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        probe.attach(controller.view)
        return controller
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) {
        // A delayed, local page selection. Do not load resources or use a network stack.
        let version = model.x
        let page = version > 0 ? URL(fileURLWithPath: "/fixture/\(version)") : nil
        probe.apply(page.flatMap { Int($0.lastPathComponent) } ?? 0, to: controller.view)
    }
    static func dismantleUIViewController(_ controller: UIViewController, coordinator: CCRepProbe) {
        coordinator.detach(controller.view)
    }
}

@available(iOS 17.0, *)
private struct CCRepLabel: UIViewRepresentable {
    let value: Int
    let probe: CCRepProbe
    func makeCoordinator() -> CCRepProbe { probe }
    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        probe.attach(label)
        return label
    }
    func updateUIView(_ label: UILabel, context: Context) { probe.apply(value, to: label) }
    static func dismantleUIView(_ label: UILabel, coordinator: CCRepProbe) { coordinator.detach(label) }
}

@available(iOS 17.0, *)
private struct CCRepControl: View {
    let suite: CCRepSuite
    var body: some View { CCRepLabel(value: suite.control.x, probe: suite.label) }
}

@available(iOS 17.0, *)
private struct CCRepRoot: View {
    @ObservedObject var suite: CCRepSuite
    var body: some View {
        let _ = suite.bodies += 1
        VStack {
            if suite.mounted {
                CCRepEditor(model: suite.editors[suite.slot], probe: suite.editor).frame(height: 60)
                CCRepPage(model: suite.pages[suite.slot], probe: suite.page).frame(height: 60)
                CCRepControl(suite: suite).frame(height: 30)
            }
            CCObsPumpView()
        }
    }
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_repr16")
public func cc_selftest_repr16() {
    let log = CCRoundLog("repr16", afterHost: true, timeout: 30)
    let suite = CCRepSuite()
    let before = ccObsTestStats()
    guard let window = log.host(CCRepRoot(suite: suite)) else { return }
    log.afterInitialLayout(in: window) {
        let initialBodies = suite.bodies
        weak var firstEditor = suite.editor.owner
        weak var firstPage = suite.page.owner
        var pageCallsAtReplacement = 0
        var atDetach: [Int] = []
        for p in suite.probes { p.check(log, "initial", 0) }
        suite.editors[0].x = 1
        suite.pages[0].x = 2
        suite.control.x = 3
        ccReadSteps([
            (0.6, {
                suite.editor.check(log, "delayed", 1)
                suite.page.check(log, "delayed", 2)
                suite.label.check(log, "delayed", 3)
                log.check(suite.bodies == initialBodies, "parent", "no parent reevaluation",
                          "bodies=\(suite.bodies) initial=\(initialBodies)")
                suite.editors[1].x = 4
                suite.pages[1].x = 5
                suite.slot = 1
            }),
            (0.6, {
                suite.editor.check(log, "replacement", 4)
                suite.page.check(log, "replacement", 5)
                pageCallsAtReplacement = suite.page.updates
                log.check(firstEditor === suite.editor.owner && firstPage === suite.page.owner &&
                          suite.editor.made == 1 && suite.page.made == 1, "reuse", "same owners",
                          "editor=\(suite.editor.made) page=\(suite.page.made)")
                suite.editors[0].x = 10
                suite.pages[0].x = 11
            }),
            (0.5, {
                suite.editor.check(log, "old", 4)
                suite.page.check(log, "old", 5)
                log.check(pageCallsAtReplacement == 3 && suite.page.updates == pageCallsAtReplacement,
                          "old.page.calls", "3 calls before and after old-model writes",
                          "replacement=\(pageCallsAtReplacement) old=\(suite.page.updates)")
                for n in 20...50 {
                    suite.editors[1].x = n
                    suite.pages[1].x = n + 1
                }
            }),
            (0.7, {
                suite.editor.check(log, "burst", 50)
                suite.page.check(log, "burst", 51)
                for p in [suite.editor, suite.page] {
                    log.check(p.changes == 4, "size.\(p.name)", "one effective invalidation per version",
                              "changes=\(p.changes) calls=\(p.updates)")
                }
                // Allow delivery before removal, but never replay after dismantle.
                suite.editors[1].x = 52
                suite.pages[1].x = 53
                suite.mounted = false
            }),
            (0.8, {
                for p in suite.probes {
                    log.check(p.removed == 1 && p.owner == nil, "detach.\(p.name)", "one dismantle",
                              "made=\(p.made) removed=\(p.removed)")
                }
                atDetach = suite.probes.map { $0.updates }
                suite.editors[1].x = 60
                suite.pages[1].x = 61
                suite.control.x = 62
            }),
            (0.6, {
                let calls = suite.probes.map { $0.updates }
                log.check(calls == atDetach && suite.probes.allSatisfy { $0.late == 0 }, "inactive",
                          "no updates after dismantle", "calls=\(calls) detach=\(atDetach)")
                log.trace("retained editor=\(firstEditor != nil) page=\(firstPage != nil)")
                suite.mounted = true
            }),
            (0.6, {
                for (n, p) in suite.probes.enumerated() { p.check(log, "remount", 60 + n) }
                suite.editors[1].x = 70
                suite.pages[1].x = 71
            }),
            (0.6, {
                suite.editor.check(log, "second", 70)
                suite.page.check(log, "second", 71)
                let after = ccObsTestStats(sweep: true)
                log.check(after[4] == before[4], "graph", "no root fallback",
                          "roots=\(after[4] - before[4]) retainedEditor=\(firstEditor != nil) retainedPage=\(firstPage != nil)")
                log.done()
            })
        ])
    }
}
#endif
