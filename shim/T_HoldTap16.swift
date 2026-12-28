#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Which gestures fire for a short tap and for presses of different lengths when a view has a bridged UIKit tap next to a
// SwiftUI gesture. The same page runs on iOS 18 with the system's own bridge (CC_NATIVE, native/Holds.swift).
#if CC_NATIVE
typealias CCHoldBridge = UIGestureRecognizerRepresentable
#else
typealias CCHoldBridge = CCUIGestureRecognizerRepresentable
#endif

private let holdStart = CACurrentMediaTime()
nonisolated(unsafe) private var counts: [String: Int] = [:]
private func note(_ text: String) {
    counts[text, default: 0] += 1
    fputs(String(format: "[GPTCompat16][hold] %.2f %@\n", CACurrentMediaTime() - holdStart, text), stderr)
}

@MainActor private final class CCHoldTarget: NSObject {
    static let shared = CCHoldTarget()
    @objc func fired(_ recognizer: UIGestureRecognizer) { note("\(recognizer.name ?? "?") own.\(recognizer.state.rawValue)") }
}
private struct CCHoldTap: CCHoldBridge {
    let name: String
    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let recognizer = UITapGestureRecognizer(target: CCHoldTarget.shared, action: #selector(CCHoldTarget.fired(_:)))
        recognizer.name = name
        note("made \(name)")
        return recognizer
    }
    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        note("\(name) TAP.\(recognizer.state.rawValue)")
    }
}

// Reports touches from beside the event path.
private extension UIWindow {
    @objc func cc_holdSend(_ event: UIEvent) {
        for touch in event.allTouches ?? [] {
            switch touch.phase {
            case .began: CCHoldPage.began = touch.timestamp; note("down y=\(Int(touch.location(in: nil).y))")
            case .ended: note(String(format: "up after %.2f", touch.timestamp - CCHoldPage.began))
            case .cancelled: note("cancelled")
            default: break
            }
        }
        cc_holdSend(event)
    }
}

struct CCHoldPage: View {
    @MainActor static var began = 0.0
    private func pad(_ name: String) -> some View {
        Text(name).frame(width: 300, height: 50).background(Color.cyan).contentShape(Rectangle())
    }
    private func press(_ name: String) -> some Gesture {
        LongPressGesture(minimumDuration: 0.5).onEnded { _ in note("\(name) hold") }
    }
    var body: some View {
        VStack(spacing: 10) {
            pad("first").gesture(CCHoldTap(name: "first")).highPriorityGesture(press("first"))
            pad("later").gesture(CCHoldTap(name: "later")).gesture(press("later"))
            pad("inner").gesture(press("inner")).gesture(CCHoldTap(name: "inner"))
            pad("both").gesture(CCHoldTap(name: "both")).simultaneousGesture(press("both"))
            pad("drag").gesture(CCHoldTap(name: "drag"))
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in }.onEnded { _ in note("drag drag") })
            pad("plain").gesture(CCHoldTap(name: "plain"))
            Button { note("button action") } label: { pad("button") }.buttonStyle(.plain).gesture(CCHoldTap(name: "button"))
            pad("tapped").onTapGesture { note("tapped own") }.gesture(CCHoldTap(name: "tapped"))
            pad("menu").gesture(CCHoldTap(name: "menu")).contextMenu { Button("One") {} }
            Button { note("end") } label: { pad("end") }.buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

@MainActor func ccHoldWatch(_ window: UIWindow) {
    if let old = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:))),
       let new = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.cc_holdSend(_:))) { method_exchangeImplementations(old, new) }
    note("ready top=\(window.safeAreaInsets.top) size=\(window.bounds.size)")
}

#if !CC_NATIVE
@MainActor @_cdecl("cc_selftest_holdtap16")
public func ccSelftestHoldTap16() {
    let log = CCRoundLog("holdtap16", afterHost: true, timeout: 620)
    _ = log.host(CCHoldPage(), staged: true) { window in
        window.windowLevel = UIWindow.Level(rawValue: 1)
        window.makeKeyAndVisible()
        log.afterInitialLayout(in: window) {
            ccHoldWatch(window)
            log.check(window.isKeyWindow, "hold.ready", "key window", "\(window.bounds.size)")
            // Each of the first six rows gets a tap and presses of 0.7, 1.1 and 1.6 s. The expected numbers are iOS 18's.
            // Not the same there: "both" reports the taps after its presses too, and a bridged tap around a button or a
            // SwiftUI tap stays silent. SwiftUI on iOS 16 has a single recognizer for all of these.
            @MainActor func finish() {
                func n(_ name: String) -> Int { counts[name, default: 0] }
                for row in ["first", "later", "inner"] {
                    log.check(n("\(row) TAP.3") == 1 && n("\(row) hold") == 3, "hold.\(row)", "one tap, three long presses",
                              "taps=\(n("\(row) TAP.3")) holds=\(n("\(row) hold"))")
                }
                log.check(n("both hold") == 3 && n("both TAP.3") >= 1, "hold.both", "three long presses", "taps=\(n("both TAP.3"))")
                log.check(n("drag TAP.3") == 3 && n("drag drag") == 4, "hold.drag", "taps beside a drag from the first moment",
                          "taps=\(n("drag TAP.3")) drags=\(n("drag drag"))")
                log.check(n("plain TAP.3") == 3, "hold.plain", "taps up to 1.5 s", "taps=\(n("plain TAP.3"))")
                log.check(n("button action") == 1 && n("tapped own") == 1, "hold.inside", "the inner actions",
                          "button=\(n("button action")) tap=\(n("tapped own")) bridged=\(n("button TAP.3")),\(n("tapped TAP.3"))")
                log.check(n("menu TAP.3") == 1, "hold.menu", "one tap, none after the menu", "taps=\(n("menu TAP.3"))")
                log.done()
            }
            @MainActor func poll() {
                guard !window.isHidden else { return }
                if counts["end"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 6) { finish() } }
                else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { poll() } }
            }
            poll()
        }
    }
}
#endif
#endif
