#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// While the keyboard moves, the room at the end of a page inside a TabView must follow the floating search bar.
// Reads both on every frame; the error is (bottom inset of the list) - (part of the list below the bar's top edge).
private struct CCKeyPage: Identifiable { let id: Int }
private struct CCKeyMark: UIViewRepresentable {
    let name: String
    func makeUIView(context: Context) -> UIView { let v = UIView(); v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: UIView, context: Context) { v.accessibilityIdentifier = name }
}
private struct CCKeyScreen: View {
    let paged: Bool
    @State private var tab = 0
    @State private var text = ""
    private var list: some View {
        ScrollView { VStack(spacing: 0) { ForEach(0..<30, id: \.self) { Text("File \($0)").frame(maxWidth: .infinity).frame(height: 60) } } }
            .background(CCKeyMark(name: "key.list"))
    }
    var body: some View {
        Group {
            if paged {
                TabView(selection: $tab) {
                    CCTabContentBuilder<Int>.Content(content: ccSpaceRows((0..<2).map { CCKeyPage(id: $0) }) { p in
                        CCTab(value: p.id) { list.toolbarVisibility(.hidden, for: .tabBar) }
                    })
                }.tabViewStyle(CCTabBarOnlyTabViewStyle()).id(0)
                    .contentMargins(.top, nil, for: CCContentMarginPlacement.scrollContent)
            } else { list }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TextField("Search", text: $text).frame(height: 56).background(CCKeyMark(name: "key.bar")).background(Color.gray)
        }
    }
}

@MainActor private final class CCKeyWatch: NSObject {
    let window: UIWindow, done: ([(Double, CGFloat, CGFloat)]) -> Void, seconds: Double
    private var rows: [(Double, CGFloat, CGFloat)] = []
    private let start = CACurrentMediaTime()
    init(_ w: UIWindow, seconds: Double, done: @escaping ([(Double, CGFloat, CGFloat)]) -> Void) {
        window = w; self.seconds = seconds; self.done = done; super.init()
        CADisplayLink(target: self, selector: #selector(tick(_:))).add(to: .main, forMode: .common)
    }
    static func find(_ name: String, _ v: UIView) -> UIView? {
        if v.accessibilityIdentifier == name { return v }
        for s in v.subviews { if let f = find(name, s) { return f } }
        return nil
    }
    static func scroll(_ w: UIWindow) -> UIScrollView? {
        var found: UIScrollView?
        func visit(_ v: UIView) {
            if let s = v as? UIScrollView, s.contentSize.height > 1500, s.window != nil { found = found ?? s }
            v.subviews.forEach(visit)
        }
        visit(w); return found
    }
    @objc private func tick(_ link: CADisplayLink) {
        let t = CACurrentMediaTime() - start
        if let s = Self.scroll(window), let bar = Self.find("key.bar", window) {
            let need = s.convert(s.bounds, to: window).maxY - bar.convert(bar.bounds, to: window).minY
            rows.append((t, s.adjustedContentInset.bottom, need))
        }
        if t > seconds { link.invalidate(); done(rows) }
    }
}

@MainActor private func ccKeyRun(_ name: String, paged: Bool) {
    let log = CCRoundLog(name, afterHost: true, timeout: 25)
    _ = log.host(CCKeyScreen(paged: paged), staged: true) { w in
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }
        w.makeKey()
        @MainActor func report(_ phase: String, _ rows: [(Double, CGFloat, CGFloat)]) {
            let error = rows.map { abs($0.1 - $0.2) }, bad = error.filter { $0 > 8 }.count
            var run = 0, longest = 0
            for e in error { run = e > 8 ? run + 1 : 0; longest = max(longest, run) }
            log.trace("\(phase) frames=\(rows.count) worst=\(error.max() ?? -1) over8=\(bad) longest=\(longest) needs=\(rows.first?.2 ?? -1)...\(rows.last?.2 ?? -1)")
            for r in rows where abs(r.1 - r.2) > 8 { log.trace("  \(phase) t=\(Int(r.0 * 1000)) inset=\(r.1) need=\(r.2)") }
            log.check(rows.count > 10 && (error.last ?? 99) < 1, "\(phase).end", "inset follows the bar", "\(rows.last.map { "\($0.1) \($0.2)" } ?? "none")")
            log.check(longest <= 1, "\(phase).steady", "no more than one frame off", "\(longest)")
        }
        log.afterInitialLayout(in: w) {
            guard let field = CCRoundLog.find(UITextField.self, in: w) else { log.check(false, "field", "UITextField", "none"); log.done(); return }
            field.becomeFirstResponder()
            _ = CCKeyWatch(w, seconds: 2.5) { up in
                report("up", up)
                log.check((up.last?.2 ?? 0) > 200, "keyboard", "on screen", "\(up.last?.2 ?? 0)")
                field.resignFirstResponder()
                _ = CCKeyWatch(w, seconds: 2.0) { down in
                    report("down", down)
                    previous?.makeKey()
                    log.done()
                }
            }
        }
    }
}
@MainActor @_cdecl("cc_selftest_marginskey")
public func cc_selftest_marginskey() { ccKeyRun("marginskey", paged: true) }
@MainActor @_cdecl("cc_selftest_marginsplain")
public func cc_selftest_marginsplain() { ccKeyRun("marginsplain", paged: false) }
#endif
