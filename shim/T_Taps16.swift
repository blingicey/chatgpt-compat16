#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Real touches (tools/TapsTouch.swift) on the arrangements that lost them on iOS 16. The first round has Touch16.m switched
// off and only records what the system does; the second must reach every button.
@_silgen_name("cc16_test_set_original") private func ccOriginal(_ on: Bool)

@MainActor private final class CCTapEvents16: NSObject {
    var round = 0                                   // 0: as the system does it, 1: with the library
    var send = [0, 0], code = [0, 0], scrolled = [0, 0], outer = [0, 0], outerScrolled = [0, 0]
    var plus = 0, plusHold = 0, native = 0, nativeHold = 0, end = false
    @objc func codeTap() { code[round] += 1 }
    @objc func scrolledTap() { scrolled[round] += 1 }
}

// Turns every touch down, as a view does that is only there for a menu.
private final class CCDecliningView16: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}
private struct CCDecline16: UIViewRepresentable {
    func makeUIView(context: Context) -> CCDecliningView16 { CCDecliningView16() }
    func updateUIView(_ view: CCDecliningView16, context: Context) {}
}
private struct CCCodeButton16: UIViewRepresentable {
    let events: CCTapEvents16, action: Selector
    func makeUIView(context: Context) -> UIButton {
        let view = UIButton(type: .system)
        view.setTitle("Copy", for: .normal)
        view.addTarget(events, action: action, for: .touchUpInside)
        return view
    }
    func updateUIView(_ view: UIButton, context: Context) {}
}

private struct CCTapsPage16: View {
    let e: CCTapEvents16
    private func pad(_ name: String) -> some View {
        Text(name).frame(width: 300, height: 50).background(Color.cyan).contentShape(Rectangle())
    }
    var body: some View {
        VStack(spacing: 10) {
            Button { e.round = 1; ccOriginal(false) } label: { pad("Mode") }
            Button { e.send[e.round] += 1 } label: { pad("Send") }.overlay(CCDecline16())
            HStack(spacing: 0) {
                CCCodeButton16(events: e, action: #selector(CCTapEvents16.codeTap)).frame(width: 120, height: 50)
                Spacer(minLength: 0)
            }
            .frame(width: 300, height: 50).contentShape(Rectangle()).onTapGesture { e.outer[e.round] += 1 }
            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        CCCodeButton16(events: e, action: #selector(CCTapEvents16.scrolledTap)).frame(width: 120, height: 50)
                        Spacer(minLength: 0)
                    }.frame(width: 300, height: 50)
                    ForEach(0..<30) { Text("Row \($0)").frame(width: 300, height: 40) }
                }
                .contentShape(Rectangle()).onTapGesture { e.outerScrolled[e.round] += 1 }
            }.frame(width: 300, height: 200)
            Button { e.plus += 1 } label: { pad("Plus") }
                .cc16HighPriorityGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in e.plusHold += 1 }, including: .all)
            Button { e.native += 1 } label: { pad("Native") }
                .highPriorityGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in e.nativeHold += 1 }, including: .all)
            Button { e.end = true } label: { pad("End") }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

@MainActor @_cdecl("cc_selftest_taps16")
public func ccSelftestTaps16() {
    let log = CCRoundLog("taps16", afterHost: true, timeout: 620)
    let e = CCTapEvents16()
    ccOriginal(true)
    log.onDone = { ccOriginal(false) }
    _ = log.host(CCTapsPage16(e: e), staged: true) { window in
        window.windowLevel = UIWindow.Level(rawValue: 1)
        window.makeKeyAndVisible()
        log.afterInitialLayout(in: window) {
            guard let scroll = CCRoundLog.find(UIScrollView.self, in: window) else {
                log.check(false, "taps.ready", "mounted scroll", "missing"); log.done(); return
            }
            log.check(window.isKeyWindow, "taps.ready", "key window", "scroll=\(scroll.convert(scroll.bounds, to: nil))")
            let y = scroll.contentOffset.y
            @MainActor func finish() {
                log.trace("iOS 16 alone: send=\(e.send[0]) code=\(e.code[0]) scrolled=\(e.scrolled[0]) " +
                          "outer=\(e.outer[0]) outerScrolled=\(e.outerScrolled[0]) plus=\(e.native) hold=\(e.nativeHold)")
                log.check(e.send[1] == 1, "taps.send", "one tap through the declining view", "send=\(e.send[1]) alone=\(e.send[0])")
                log.check(e.code[1] == 1, "taps.code", "one tap on the control",
                          "code=\(e.code[1]) alone=\(e.code[0]) outer=\(e.outer)")
                log.check(e.scrolled[1] == 1, "taps.scrolled", "one tap, none from the drag",
                          "scrolled=\(e.scrolled[1]) alone=\(e.scrolled[0]) outer=\(e.outerScrolled)")
                log.check(e.outer[1] >= 1 && e.outer[1] <= 2, "taps.beside", "the view's own tap still arrives", "outer=\(e.outer)")
                log.check(scroll.contentOffset.y - y > 40, "taps.drag", "the drag scrolled", "delta=\(scroll.contentOffset.y - y)")
                log.check(e.plus == 1 && e.plusHold == 1, "taps.plus", "one short tap, one long press",
                          "plus=\(e.plus) hold=\(e.plusHold) alone=\(e.native),\(e.nativeHold)")
                log.done()
            }
            @MainActor func poll() {
                guard !window.isHidden else { return }
                if e.end { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { finish() } }
                else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { poll() } }
            }
            poll()
        }
    }
}

// Many short taps in turn on four kinds of button. Each one that reached the window must have its effect.
@MainActor private final class CCRepeatEvents16: NSObject {
    static let shared = CCRepeatEvents16()
    static let rows = ["plain", "press", "send", "bridge", "end"]
    var touched = [0, 0, 0, 0, 0], fired = [0, 0, 0, 0, 0], held = 0, lost = [String](), last = -1, began = 0.0
    func fire(_ row: Int) { fired[row] += 1; last = -1 }
}
private extension UIWindow {
    @objc func cc_repeatSend(_ event: UIEvent) {
        let e = CCRepeatEvents16.shared
        for touch in event.allTouches ?? [] {
            if touch.phase == .began { e.began = touch.timestamp }
            if touch.phase == .cancelled { e.lost.append("(cancelled)") }
            guard touch.phase == .ended else { continue }
            if e.last >= 0 { e.lost.append("\(CCRepeatEvents16.rows[e.last])#\(e.touched[e.last])") }
            let row = Int((touch.location(in: nil).y - 47) / 60)
            guard (0..<5).contains(row) else { continue }
            e.touched[row] += 1; e.last = row
            let time = touch.timestamp - e.began, late = ProcessInfo.processInfo.systemUptime - touch.timestamp
            if time > 0.3 || late > 0.1 { e.lost.append(String(format: "(%@#%d %.2f s, %.2f late)", CCRepeatEvents16.rows[row], e.touched[row], time, late)) }
        }
        cc_repeatSend(event)
    }
}
private struct CCRepeatTap16: CCUIGestureRecognizerRepresentable {
    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer { UITapGestureRecognizer() }
    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) { CCRepeatEvents16.shared.fire(3) }
}
private struct CCRepeatPage16: View {
    private let e = CCRepeatEvents16.shared
    private func pad(_ name: String) -> some View {
        Text(name).frame(width: 300, height: 50).background(Color.cyan).contentShape(Rectangle())
    }
    var body: some View {
        VStack(spacing: 10) {
            Button { e.fire(0) } label: { pad("Plain") }
            Button { e.fire(1) } label: { pad("Press") }
                .cc16HighPriorityGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in e.held += 1 }, including: .all)
            Button { e.fire(2) } label: { pad("Send") }.overlay(CCDecline16())
            pad("Bridge").gesture(CCRepeatTap16())
            Button { e.fire(4) } label: { pad("End") }
            ScrollView { LazyVStack(spacing: 0) { ForEach(0..<400) { Text("Row \($0)").frame(width: 300, height: 40) } } }
                .frame(width: 300, height: 200)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

@MainActor @_cdecl("cc_selftest_taprepeat16")
public func ccSelftestTapRepeat16() {
    let log = CCRoundLog("taprepeat16", afterHost: true, timeout: 620)
    let e = CCRepeatEvents16.shared
    _ = log.host(CCRepeatPage16(), staged: true) { window in
        window.windowLevel = UIWindow.Level(rawValue: 1)
        window.makeKeyAndVisible()
        log.afterInitialLayout(in: window) {
            if let old = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:))),
               let new = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.cc_repeatSend(_:))) { method_exchangeImplementations(old, new) }
            log.check(window.isKeyWindow, "repeat.ready", "key window", "\(window.bounds.size)")
            @MainActor func finish() {
                log.trace("not fired or slow: \(e.lost)")
                for row in 0..<4 {
                    log.check(e.touched[row] > 0 && e.fired[row] == e.touched[row], "repeat.\(CCRepeatEvents16.rows[row])", "every tap",
                              "touched=\(e.touched[row]) fired=\(e.fired[row])")
                }
                log.check(e.held == 0, "repeat.held", "no long press", "\(e.held)")
                log.done()
            }
            @MainActor func poll() {
                guard !window.isHidden else { return }
                if e.fired[4] > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { finish() } }
                else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { poll() } }
            }
            poll()
        }
    }
}
#endif
