#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// A private, local root with the same generic shape as the iOS 16 scene.
// No application view or account contents are inspected.
private struct RootModifier: ViewModifier {
    func body(content: Content) -> some View { content }
}
private final class SceneReadback {
    var set: ((Int) -> Void)?
    var value = -1
    var resets = 0
    var appearances = 0
    var events: [String] = []
    func event(_ name: String) {
        events.append("\(name) value=\(value) resets=\(resets)")
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cc_out")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? events.joined(separator: "\n").write(to: dir.appendingPathComponent("lifecycle.txt"), atomically: true, encoding: .utf8)
    }
}
private struct SceneCounter: View {
    let probe: SceneReadback
    @State private var value = 0
    var body: some View {
        if value == 0 && probe.value == 37 { probe.resets += 1 }
        probe.value = value
        probe.set = { value = $0 }
        return Text(verbatim: String(value)).onAppear { probe.appearances += 1 }
    }
}

@MainActor @_cdecl("cc_selftest_scene")
public func cc_selftest_scene() {
    ccStartClaudeChatCycle()
    let report = CCRoundLog("scene"), probe = SceneReadback()
    guard let ws = UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene}).first else {
        report.check(false,"window","connected","none"); report.done(); return
    }
    let box = CCLazyWindowContent { SceneCounter(probe: probe) }
    let w = UIWindow(windowScene: ws)
    w.windowLevel = UIWindow.Level(rawValue: 1)
    let initial = AnyView(SceneCounter(probe: probe)).modifier(RootModifier())
    let controller = UIHostingController(rootView: initial)
    w.rootViewController = controller
    w.isHidden = false
    ccLazyRefresh(box.token)
    @MainActor func cleanup() {
        CCLazyWindowContent.all.removeValue(forKey: box.token)
        w.isHidden = true; w.rootViewController = nil; w.windowScene = nil
        probe.set = nil
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
        probe.set?(37)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let appearances = probe.appearances
            report.check(probe.value == 37 && appearances > 0, "seed", "37", "\(probe.value)")
            controller.rootView = initial
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) {
                let ok = probe.value == 37 && probe.resets == 0 && probe.appearances == appearances
                report.check(ok, "repush", "37 and no new appearance", "value=\(probe.value) resets=\(probe.resets) appeared=\(probe.appearances)/\(appearances)")
                let alert = UIAlertController(title: "Local scene test", message: nil, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                controller.present(alert, animated: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    report.check(controller.presentedViewController === alert, "alert", "presented", "shown=\(alert.viewIfLoaded?.window != nil)")
                    alert.dismiss(animated: false)
                    probe.event("ready")
                    report.done()
                    if getenv("CC_SCENE_CYCLE") == nil { cleanup(); return }
                    let center = NotificationCenter.default
                    // simctl can take longer than 38 s to bring the app
                    // back. Keep the observer alive through the actual pair.
                    var tokens: [NSObjectProtocol] = []
                    var backgrounded = false
                    @MainActor func finishCycle() {
                        guard !tokens.isEmpty else { return }
                        tokens.forEach { center.removeObserver($0) }
                        tokens.removeAll()
                        cleanup()
                    }
                    tokens.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
                        backgrounded = true
                        probe.event("background")
                    })
                    tokens.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                        guard backgrounded else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                            guard !tokens.isEmpty else { return }
                            probe.event("active")
                            finishCycle()
                        }
                    })
                    DispatchQueue.main.asyncAfter(deadline: .now() + 180) {
                        guard !tokens.isEmpty else { return }
                        probe.event("timeout")
                        finishCycle()
                    }
                }
            }
        }
    }
}

// Disposable simulator only. Request display of the OS alert, leave it
// unanswered and do not register for notifications. Schedule this last.
import UserNotifications

@MainActor @_cdecl("cc_selftest_sceneprompt")
public func cc_selftest_sceneprompt() {
    let report = CCRoundLog("sceneprompt")
    guard getenv("CC_SCENE_CYCLE") != nil else {
        report.check(false, "scope", "dedicated scene run", "flag missing")
        report.done()
        return
    }
    let center = NotificationCenter.default
    let probe = SceneReadback()
    let token = center.addObserver(forName: UIApplication.willResignActiveNotification, object:nil, queue:.main) { _ in
        probe.resets += 1
    }
    UNUserNotificationCenter.current().requestAuthorization(options:[.alert]) { _,_ in }
    DispatchQueue.main.asyncAfter(deadline:.now()+4.5) {
        center.removeObserver(token)
        let inactive = UIApplication.shared.applicationState == .inactive
        report.check(probe.resets > 0 && inactive, "interrupt", "system alert interrupts scene",
                     "resign=\(probe.resets) inactive=\(inactive)")
        report.done()
    }
}
#endif
