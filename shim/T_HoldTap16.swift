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
private func note(_ text: String) {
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
        }
    }
}
#endif
#endif
