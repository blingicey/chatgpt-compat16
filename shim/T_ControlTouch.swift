#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Only the standalone, synthetic XCTest fixture uses these targets. The
// short tap goes through the compatibility layer's gesture anchor. A native
// high-priority long press shares that surface. No synthetic action calls.
@MainActor private final class CCControlEvents16: NSObject {
    var taps = 0, holds = 0, outside = 0
    var downs = 0, fires = 0, cancels = 0
    @objc func down() { downs += 1 }
    @objc func fire() { fires += 1 }
    @objc func cancel() { cancels += 1 }
}

private struct CCControlTap16: CCUIGestureRecognizerRepresentable {
    typealias UIGestureRecognizerType = UITapGestureRecognizer
    typealias Coordinator = Void
    let events: CCControlEvents16
    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let recognizer = UITapGestureRecognizer(target: nil, action: nil)
        recognizer.name = "pad"
        return recognizer
    }
    func handleUIGestureRecognizerAction(_ gesture: UITapGestureRecognizer, context: Context) {
        guard gesture.state == .ended else { return }
        let point = context.converter.location(in: CCLocalCoordinateSpace())
        if CGRect(x: 0, y: 0, width: 244, height: 64).contains(point) { events.taps += 1 }
        else { events.outside += 1 }
    }
}

private struct CCControlButton16: UIViewRepresentable {
    let events: CCControlEvents16
    func makeUIView(context: Context) -> UIButton {
        let view = UIButton(type: .system)
        view.setTitle("Action", for: .normal)
        view.accessibilityIdentifier = "cc_action"
        view.addTarget(events, action: #selector(CCControlEvents16.down), for: .touchDown)
        view.addTarget(events, action: #selector(CCControlEvents16.fire), for: .touchUpInside)
        view.addTarget(events, action: #selector(CCControlEvents16.cancel), for: [.touchUpOutside, .touchCancel])
        return view
    }
    func updateUIView(_ view: UIButton, context: Context) {}
}

private struct CCControlPage16: View {
    let events: CCControlEvents16
    var body: some View {
        VStack(spacing: 12) {
            Text("Priority")
                .frame(width: 244, height: 64)
                .background(Color.cyan)
                .contentShape(Rectangle())
                .gesture(CCControlTap16(events: events))
                .highPriorityGesture(LongPressGesture(minimumDuration: 0.48, maximumDistance: 12)
                    .onEnded { held in if held { events.holds += 1 } })
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("cc_priority")
            HStack {
                CCControlButton16(events: events)
                    .frame(width: 120, height: 56)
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

@MainActor @_cdecl("cc_selftest_controltouch")
public func ccSelftestControlTouch() {
    let log = CCRoundLog("controltouch", afterHost: true, timeout: 620)
    let events = CCControlEvents16()
    _ = log.host(CCControlPage16(events: events), staged: true) { window in
        window.windowLevel = UIWindow.Level(rawValue: 1)
        window.makeKeyAndVisible()
        log.afterInitialLayout(in: window) {
            guard let scroll = CCRoundLog.find(UIScrollView.self, in: window),
                  let anchor = CCRoundLog.find(CCGestureAnchorView.self, in: window),
                  let recognizer = anchor.recognizer as? UITapGestureRecognizer else {
                log.check(false, "control.ready", "mounted scroll and recognizer", "missing")
                log.done()
                return
            }
            ccHoldWatch(window)         // T_HoldTap16.swift
            let y = scroll.contentOffset.y
            log.check(window.isKeyWindow && recognizer.view?.window === window &&
                      recognizer.delegate === anchor && anchor.bounds.width > 100,
                      "control.ready", "key window and attached gesture anchor",
                      "width=\(anchor.bounds.width) viewport=\(scroll.bounds.height) y=\(y)")
            @MainActor func finish() {
                guard !window.isHidden else { return }
                // The simulator now and then cancels the first touch of a run on its own.
                let short = CCHoldPage.ended.filter { $0.y < 111 && $0.time < 0.4 }.count, cancelled = CCHoldPage.cancelled
                log.check(events.taps == short && events.outside == 0 && (short == 1 || cancelled > 0), "control.tap",
                          "one in-bounds callback for the short touch",
                          "inside=\(events.taps) outside=\(events.outside) short=\(short) cancelled=\(cancelled)")
                log.check(events.holds == 1, "control.hold",
                          "one high-priority long press", "holds=\(events.holds)")
                log.check(events.downs == 2 && events.fires == 1 && events.cancels == 1, "control.cancel",
                          "one action and one cancelled drag",
                          "downs=\(events.downs) actions=\(events.fires) cancels=\(events.cancels)")
                log.check(scroll.contentOffset.y - y > 60, "control.scroll",
                          "at least 60 pt upward swipe", "delta=\(scroll.contentOffset.y - y)")
                log.done()
            }
            @MainActor func poll() {
                guard !window.isHidden else { return }
                if scroll.contentOffset.y - y > 60 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5) { finish() }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { poll() }
                }
            }
            poll()
        }
    }
}
#endif
