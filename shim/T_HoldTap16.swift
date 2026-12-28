#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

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

private struct CCHoldTap: CCHoldBridge {
    let name: String
    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer { UITapGestureRecognizer() }
    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { note("\(name) TAP") }
    }
}

// Reports touches and takes no part in anything.
private final class CCHoldWatch: UIGestureRecognizer {
    private var began = 0.0
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        began = touches.first?.timestamp ?? 0
        note("down y=\(Int(touches.first?.location(in: nil).y ?? -1))")
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        note(String(format: "up after %.2f", (touches.first?.timestamp ?? 0) - began)); state = .failed
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { note("cancelled"); state = .failed }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}

struct CCHoldPage: View {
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
    let watch = CCHoldWatch()
    watch.cancelsTouchesInView = false
    window.addGestureRecognizer(watch)
    note("ready top=\(window.safeAreaInsets.top) size=\(window.bounds.size)")
}

#if !CC_NATIVE
@MainActor @_cdecl("cc_selftest_holdtap16")
public func ccSelftestHoldTap16() {
    let log = CCRoundLog("holdtap16", afterHost: true, timeout: 400)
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
