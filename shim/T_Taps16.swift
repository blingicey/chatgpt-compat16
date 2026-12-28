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
    let log = CCRoundLog("taps16", afterHost: true, timeout: 280)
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
#endif
