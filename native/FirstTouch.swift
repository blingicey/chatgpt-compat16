// The layout of shim/T_ControlTouch.swift with nothing of ours in the process: does the system
// cancel the first touch here too? UIWindow.sendEvent only reports what the window is given.
import SwiftUI
import UIKit

private let start = CACurrentMediaTime()
private func note(_ text: String) {
    fputs(String(format: "[first] %.2f %@\n", CACurrentMediaTime() - start, text), stderr)
}

extension UIWindow {
    @objc func first_send(_ event: UIEvent) {
        for touch in event.allTouches ?? [] {
            switch touch.phase {
            case .began: note("down y=\(Int(touch.location(in: nil).y))")
            case .ended: note("up")
            case .cancelled: note("cancelled")
            default: break
            }
        }
        first_send(event)
    }
}

private struct Page: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("Priority").frame(width: 244, height: 64).background(Color.cyan).contentShape(Rectangle())
                .onTapGesture { note("tapped") }
                .accessibilityAddTraits(.isButton).accessibilityIdentifier("cc_priority")
            HStack {
                Button("Action") { note("action") }.frame(width: 120, height: 56).accessibilityIdentifier("cc_action")
                Spacer()
            }
            .padding(.horizontal, 18)
            ScrollView {
                VStack(spacing: 0) {
                    Text("Start").frame(height: 64).accessibilityIdentifier("cc_scroll_start")
                    ForEach(1..<51) { row in Text("Row \(row)").frame(height: 56) }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

@main struct FirstTouch: App {
    init() {
        let old = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:)))!
        method_exchangeImplementations(old, class_getInstanceMethod(UIWindow.self, #selector(UIWindow.first_send(_:)))!)
        note("PASS control.ready first page")
    }
    var body: some Scene { WindowGroup { Page() } }
}
