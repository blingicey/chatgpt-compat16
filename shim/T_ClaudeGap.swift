#if targetEnvironment(simulator)
// The URL cases below are adapted from px86-dev/Encore-Lite tests/mobile/URLParts.swift at af53e2a (GPL-3.0).
// Changes: run against this library's exported getters inside the test host, compared with the system
// Foundation overlay only in a forked child.
//
// CC_SELFTEST=claudegap: the audit items in .ci/handoff/encore_gap.md that the Claude profile can reach.
//   la.*    LAContext with iOS 18 companion policies 3/4 (MAIN +0x25d1414): native answer kept for 1/2,
//           the documented unknown-policy exception becomes "not available", one reply.
//   url.*   URL component getters for missing parts (MAIN +0xf7fac host, +0x85f1c path).
//   start.* Task.startOnMainActor (MAIN +0x17af288, +0x1124a0): exactly once, on the main thread, order
//           relative to a dismissal that the caller performs right after the call.
//   rep.*   A UIViewRepresentable that reads an observable only in updateUIView, never in a body: a delayed
//           value reaches it once, nothing reaches it after it was dismantled.
//   name.*  Objective-C names of hosting controllers whose generic argument contains `any Collection<Int>`.
import Foundation
import LocalAuthentication
import SwiftUI
import UIKit
import Observation

@_silgen_name("cc_la_test_native") private func ccLANative(_ policy: Int, _ code: UnsafeMutablePointer<Int>) -> Int32
@_silgen_name("cc_la_test_guarded")
private func ccLAGuarded(_ policy: Int, _ withError: Bool, _ code: UnsafeMutablePointer<Int>,
                         _ domain: AutoreleasingUnsafeMutablePointer<NSString?>) -> Int32
@_silgen_name("cc_la_test_evaluate")
private func ccLAEvaluate(_ policy: Int, _ done: @escaping @convention(block) (Bool, Int, Bool) -> Void) -> Int32
@_silgen_name("cc_la_test_classify") private func ccLAClassify() -> Int32
@_silgen_name("cc_gap_system_url_part")
private func ccSystemURLPart(_ part: UnsafePointer<CChar>, _ url: UnsafeRawPointer, _ encoded: Bool) -> Int32
@_silgen_name("cc_gap_name_in_child") private func ccNameInChild(_ cls: UnsafeRawPointer, _ original: Bool) -> Int32
@_silgen_name("cc_names_nameable") private func ccNameable(_ cls: AnyClass) -> Int32

// URL, then user, password, host, path, query and fragment: as written, and decoded where that differs.
private let ccURLCases: [(String, [String?], [String?]?)] = [
    ("https://accounts.google.com/o/oauth2/v2/auth?client_id=1&scope=a%20b",
     [nil, nil, "accounts.google.com", "/o/oauth2/v2/auth", "client_id=1&scope=a%20b", nil],
     [nil, nil, "accounts.google.com", "/o/oauth2/v2/auth", "client_id=1&scope=a b", nil]),
    ("com.googleusercontent.apps.1-a:/oauth2redirect?code=4%2F0A&state=x",
     [nil, nil, nil, "/oauth2redirect", "code=4%2F0A&state=x", nil],
     [nil, nil, nil, "/oauth2redirect", "code=4/0A&state=x", nil]),
    ("https://us%40er:p%3Ass@example.com:8080/a%20b?q=%C3%A9#f%20g",
     ["us%40er", "p%3Ass", "example.com", "/a%20b", "q=%C3%A9", "f%20g"],
     ["us@er", "p:ss", "example.com", "/a b", "q=\u{e9}", "f g"]),
    ("https://user@example.com", ["user", nil, "example.com", "", nil, nil], nil),
    ("https://example.com/?#", [nil, nil, "example.com", "/", "", ""], nil),
    ("mailto:someone@example.com", [nil, nil, nil, "", nil, nil], nil),
    ("file:///var/mobile/a%20b", [nil, nil, nil, "/var/mobile/a%20b", nil, nil], [nil, nil, nil, "/var/mobile/a b", nil, nil]),
    ("relative/path", [nil, nil, nil, "relative/path", nil, nil], nil),
    ("claude://login", [nil, nil, "login", "", nil, nil], nil),
    ("https://[::1]:8443/x", [nil, nil, "::1", "/x", nil, nil], nil),
]

private func ccParts(_ url: URL, _ encoded: Bool) -> [String?] {
    [url.cc16User(percentEncoded: encoded), url.cc16Password(percentEncoded: encoded), url.cc16Host(percentEncoded: encoded),
     url.cc16Path(percentEncoded: encoded), url.cc16Query(percentEncoded: encoded), url.cc16Fragment(percentEncoded: encoded)]
}

// The system getter in a child process: 0 returned, 105 trap, see T_ClaudeGapC.c.
private func ccSystemPart(_ part: String, _ url: URL, _ encoded: Bool) -> Int32 {
    var copy = url
    return withUnsafePointer(to: &copy) { address in
        part.withCString { ccSystemURLPart($0, UnsafeRawPointer(address), encoded) }
    }
}

@MainActor private func ccTestLocalAuth(_ log: CCRoundLog, _ finish: @escaping @MainActor () -> Void) {
    var native1 = 0, guarded1 = 0, native2 = 0, guarded2 = 0
    var domain: NSString?
    let n1 = ccLANative(1, &native1), g1 = ccLAGuarded(1, true, &guarded1, &domain)
    let n2 = ccLANative(2, &native2), g2 = ccLAGuarded(2, true, &guarded2, &domain)
    log.check(n1 == g1 && native1 == guarded1 && n2 == g2 && native2 == guarded2 && n1 != 2 && n2 != 2,
              "la.native", "policies 1/2 unchanged", "1:\(n1)/\(native1)=\(g1)/\(guarded1) 2:\(n2)/\(native2)=\(g2)/\(guarded2)")
    var native3 = 0, native4 = 0
    let n3 = ccLANative(3, &native3), n4 = ccLANative(4, &native4)
    var code3 = 0, code4 = 0, codeNil = 0
    var domain3: NSString?, domain4: NSString?, domainNil: NSString?
    let g3 = ccLAGuarded(3, true, &code3, &domain3), g4 = ccLAGuarded(4, true, &code4, &domain4)
    let gNil = ccLAGuarded(3, false, &codeNil, &domainNil)
    // n = native result (2 = the documented unknown-policy exception), g = guarded result (0 = NO).
    log.check(g3 == 0 && g4 == 0 && gNil == 0 && code3 == LAError.biometryNotAvailable.rawValue &&
              code4 == code3 && domain3 as String? == LAErrorDomain,
              "la.companion", "NO, LAErrorBiometryNotAvailable, no exception",
              "native3=\(n3)/\(native3) native4=\(n4)/\(native4) guarded=\(g3)/\(code3) \(g4)/\(code4) nil-error=\(gNil)")
    log.check(ccLAClassify() == 1, "la.classify", "only the unknown-policy exception", "mask=\(ccLAClassify())")
    var replies = 0, main = false, success = true, code = 0
    let raised = ccLAEvaluate(3) { ok, c, m in replies += 1; success = ok; code = c; main = m }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        log.check(raised == 0 && replies == 1 && !success && code == LAError.biometryNotAvailable.rawValue && main,
                  "la.evaluate", "one NO reply on the main queue", "raised=\(raised) replies=\(replies) code=\(code) main=\(main)")
        finish()
    }
}

@MainActor private func ccTestURLParts(_ log: CCRoundLog) {
    var wrong: [String] = []
    for (text, written, decoded) in ccURLCases {
        guard let url = URL(string: text) else { wrong.append("no URL \(text)"); continue }
        for (encoded, want) in [(true, written), (false, decoded ?? written)] where ccParts(url, encoded) != want {
            wrong.append("\(text) \(encoded ? "written" : "decoded")")
        }
    }
    log.check(wrong.isEmpty, "url.parts", "\(ccURLCases.count * 2) answers as on newer systems",
              wrong.isEmpty ? "\(ccURLCases.count * 2)" : wrong.joined(separator: "; "))
    // The system's own getters, each in a child. A present part is the control for the call itself.
    let full = URL(string: "https://user:pw@example.com/a?q=1#f")!
    let controls = ["host", "path", "user", "password", "query", "fragment"].map { ccSystemPart($0, full, true) }
    log.check(controls.allSatisfy { $0 == 0 }, "url.system.control", "all six return for present parts",
              "\(controls) size=\(MemoryLayout<URL>.size)")
    let mail = URL(string: "mailto:someone@example.com")!
    let bare = URL(string: "https://example.com")!
    let missing = [("host", mail), ("path", mail), ("user", bare), ("query", bare), ("fragment", bare), ("password", bare)]
    let outcomes = missing.map { "\($0.0)=\(ccSystemPart($0.0, $0.1, true))" }
    let ours = [mail.cc16Host(percentEncoded: true) == nil, mail.cc16Path(percentEncoded: true) == "",
                bare.cc16User(percentEncoded: true) == nil, bare.cc16Query(percentEncoded: true) == nil,
                bare.cc16Fragment(percentEncoded: true) == nil, bare.cc16Password(percentEncoded: true) == nil]
    // Observation only: 0 = the system returned, 105 = the system stopped the child with a trap.
    log.check(ours.allSatisfy { $0 }, "url.missing", "nil or empty here; system outcome recorded",
              "system \(outcomes.joined(separator: " "))")
}

private final class CCStartBox { var order: [String] = []; var runs = 0, thrown = 0; var main = true }

@MainActor private func ccTestStart(_ log: CCRoundLog, _ finish: @escaping @MainActor () -> Void) {
    let box = CCStartBox()
    _ = Task<Void, Never>.ccStartOnMainActor(priority: nil) {
        box.runs += 1; box.main = box.main && Thread.isMainThread; box.order.append("submit")
    }
    box.order.append("dismiss")
    let failing = Task<Int, any Error>.ccStartOnMainActor(priority: nil) {
        box.thrown += 1
        throw CancellationError()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
        Task { @MainActor in
            let threw = (try? await failing.value) == nil
            // The order is recorded, not required: iOS 17+ runs the first part before the call returns.
            log.check(box.runs == 1 && box.main && box.order.count == 2 && box.thrown == 1 && threw,
                      "start.once", "one run on the main thread, error delivered",
                      "runs=\(box.runs) main=\(box.main) order=\(box.order.joined(separator: ",")) thrown=\(box.thrown)")
            finish()
        }
    }
}

// MARK: representable reads made only in updateUIView

@available(iOS 17.0, *)
private final class CCGapModel: Observable {
    let reg = ObservationRegistrar()
    private var _page = "a", _shown = true
    var page: String {
        get { reg.access(self, keyPath: \.page); return _page }
        set { reg.withMutation(of: self, keyPath: \.page) { _page = newValue } }
    }
    var shown: Bool {
        get { reg.access(self, keyPath: \.shown); return _shown }
        set { reg.withMutation(of: self, keyPath: \.shown) { _shown = newValue } }
    }
}

private final class CCGapProbe {
    var updates: [String] = []
    var made = 0, dismantled = 0
}

@available(iOS 17.0, *)
private struct CCGapRep: UIViewRepresentable {
    let model: CCGapModel, probe: CCGapProbe
    final class Coordinator { let probe: CCGapProbe; init(_ p: CCGapProbe) { probe = p } }
    func makeCoordinator() -> Coordinator { Coordinator(probe) }
    func makeUIView(context: Context) -> UILabel { probe.made += 1; return UILabel() }
    func updateUIView(_ view: UILabel, context: Context) {
        let page = model.page                       // the only read of this property
        probe.updates.append(page)
        view.text = page
    }
    static func dismantleUIView(_ view: UILabel, coordinator: Coordinator) { coordinator.probe.dismantled += 1 }
}

@available(iOS 17.0, *)
private struct CCGapRepHost: View {
    let model: CCGapModel, probe: CCGapProbe
    var body: some View {
        VStack {
            if model.shown { CCGapRep(model: model, probe: probe).frame(width: 40, height: 10) }
            Color.clear.frame(width: 4, height: 4)
        }
    }
}

@available(iOS 17.0, *)
@MainActor private func ccTestRepresentable(_ log: CCRoundLog, _ finish: @escaping @MainActor () -> Void) {
    let graph = UIHostingController(rootView: Color.clear)
    graph.loadViewIfNeeded()
    let model = withExtendedLifetime(graph) { CCGapModel() }
    let probe = CCGapProbe()
    guard let window = log.host(VStack { CCGapRepHost(model: model, probe: probe); CCObsPumpView() }) else { return }
    log.afterInitialLayout(in: window) {
        let mounted = probe.updates
        model.page = "b"                                  // a later page address, read only in updateUIView
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let afterB = probe.updates
            log.check(mounted.last == "a" && afterB.last == "b" && afterB.count == mounted.count + 1,
                      "rep.delayed", "one update with the new value", "mounted=\(mounted) after=\(afterB)")
            model.shown = false
            model.page = "c"                              // same turn as the removal
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                let afterRemove = probe.updates
                model.page = "d"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    log.check(probe.dismantled == 1 && !probe.updates.contains("d") && probe.updates.count == afterRemove.count,
                              "rep.detached", "dismantled once, no update after removal",
                              "dismantled=\(probe.dismantled) made=\(probe.made) updates=\(probe.updates)")
                    model.shown = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        log.check(probe.made == 2 && probe.updates.last == "d",
                                  "rep.reinsert", "new view reads the current value", "made=\(probe.made) last=\(probe.updates.last ?? "-")")
                        _ = window
                        finish()
                    }
                }
            }
        }
    }
}

// MARK: class names

private struct CCNameBox<T>: View { var body: some View { Color.clear } }

@MainActor private func ccTestNames(_ log: CCRoundLog, _ finish: @escaping @MainActor () -> Void) {
    typealias Extended = UIHostingController<CCNameBox<any Collection<Int>>>
    typealias Ordinary = UIHostingController<CCNameBox<[Int]>>
    let extended: AnyClass = Extended.self, ordinary: AnyClass = Ordinary.self
    let pointer = UnsafeRawPointer(Unmanaged.passUnretained(extended as AnyObject).toOpaque())
    // In children first: the Swift runtime's own namer, then the installed chain. 0 = returned.
    let original = ccNameInChild(pointer, true)
    let chained = ccNameInChild(pointer, false)
    log.check(chained == 0 && ccNameable(extended) == 0 && ccNameable(ordinary) == 1, "name.child",
              "the installed namer returns for the extended existential",
              "swift-namer=\(original) installed=\(chained)")
    guard chained == 0 else { finish(); return }
    let plain = NSStringFromClass(ordinary)
    let before = NSStringFromClass(extended)
    log.check(plain.contains("HostingController") && plain.contains("CCNameBox") && !plain.contains("CCGeneric") &&
              before.contains("HostingController") && before.contains("CCGeneric"),
              "name.before", "ordinary name unchanged, extended name readable", "\(plain.count)/\(before.count)")
    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
        log.check(false, "name.presented", "scene", "none"); finish(); return
    }
    let window = UIWindow(windowScene: scene)
    window.windowLevel = UIWindow.Level(rawValue: -11)
    window.rootViewController = Extended(rootView: CCNameBox<any Collection<Int>>())
    window.isHidden = false
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
        let after = NSStringFromClass(type(of: window.rootViewController!))
        log.check(after == before, "name.presented", "same name after presentation", "\(after == before)")
        window.isHidden = true
        window.rootViewController = nil
        finish()
    }
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_claudegap")
public func ccSelftestClaudeGap() {
    let log = CCRoundLog("claudegap", afterHost: true)
    ccTestLocalAuth(log) {
        ccTestURLParts(log)
        ccTestStart(log) {
            ccTestNames(log) {
                ccTestRepresentable(log) { log.done() }
            }
        }
    }
}
#endif
