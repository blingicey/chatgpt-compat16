#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// visualEffect must not create its content again when the geometry arrives, and must look like the plain modifiers.
private final class CCFxCount { var made = [Int: Int](); var appeared = [Int: Int]() }
private struct CCFxProbe: UIViewRepresentable {
    let key: Int, count: CCFxCount
    func makeUIView(context: Context) -> CCWindowBox {
        count.made[key, default: 0] += 1
        let v = CCWindowBox(); v.isUserInteractionEnabled = false; return v
    }
    func updateUIView(_ v: CCWindowBox, context: Context) { v.tag = key }
}
private struct CCFxCell: View {
    let key: Int, count: CCFxCount
    @State private var token = UUID()
    var body: some View {
        Color.orange.frame(width: 120, height: 40).background(CCFxProbe(key: key, count: count))
            .onAppear { count.appeared[key, default: 0] += 1 }
    }
}
private struct CCFxScreen: View {
    let count: CCFxCount
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                CCFxCell(key: 1, count: count).visualEffect { e, p in e.offset(x: p.size.width / 4, y: 6) }
                CCFxCell(key: 101, count: count).offset(x: 30, y: 6)
                CCFxCell(key: 2, count: count).visualEffect { e, p in e.scaleEffect(p.size.height / 80, anchor: .topLeading).opacity(0.5).blur(radius: 2) }
                CCFxCell(key: 102, count: count).scaleEffect(0.5, anchor: .topLeading).opacity(0.5).blur(radius: 2)
                CCFxCell(key: 3, count: count).visualEffect { e, p in
                    let y = p.frame(in: .global).minY
                    return e.offset(x: y < 0 ? 40 : 0).rotationEffect(.degrees(0))
                }
                // Needs the scroll view's space, which iOS 16 cannot give: stays as it is instead of moving by a wrong amount.
                CCFxCell(key: 6, count: count).visualEffect { e, p in e.offset(x: p.frame(in: CCNamedCoordinateSpace.scrollView(axis: .vertical)).minY) }
                CCFxCell(key: 106, count: count)
                // One effect around another: each uses its own geometry (120 x 40 inside, 200 x 40 outside).
                CCFxCell(key: 4, count: count).visualEffect { e, p in e.offset(x: p.size.width / 12) }
                    .frame(width: 200).visualEffect { e, p in e.offset(x: p.size.width / 10) }
                CCFxCell(key: 104, count: count).offset(x: 30).frame(width: 200)
                Color.gray.frame(width: 10, height: 1600)
            }.padding(.top, 60)
        }
    }
}

/// The opacity a view is shown with: its own and that of everything around it.
@MainActor private func ccShownOpacity(_ view: UIView?) -> Float {
    guard var v = view else { return -1 }
    var o = v.layer.opacity
    while let p = v.superview { o *= p.layer.opacity; v = p }
    return o
}
@MainActor @_cdecl("cc_selftest_visualfx")
public func cc_selftest_visualfx() {
    let log = CCRoundLog("visualfx", afterHost: true, timeout: 20), count = CCFxCount()
    _ = log.host(CCFxScreen(count: count), staged: true) { w in
        log.afterInitialLayout(in: w) {
            var b = CCWindowBox.all(w)
            for k in [1, 2, 4, 6] { ccCompareWindow(log, "place.\(k)", b[k]?.rect, b[k + 100]?.rect, dy: -50) }
            for k in [2, 102] { log.check(abs(ccShownOpacity(b[k]) - 0.5) < 0.01, "opacity.\(k)", "0.5", "\(ccShownOpacity(b[k]))") }
            let before = b[3]
            let x0 = before?.rect.minX ?? -1
            guard let s = before?.scroll else { log.check(false, "scroll", "a scroll view", "none"); log.done(); return }
            s.setContentOffset(CGPoint(x: 0, y: 420), animated: false)
            log.afterInitialLayout(in: w) {
                b = CCWindowBox.all(w)
                log.check(abs((b[3]?.rect.minX ?? -1) - x0 - 40) < 0.51, "scrolled", "\(x0 + 40)", "\(b[3]?.rect.minX ?? -1)")
                s.setContentOffset(.zero, animated: false)
                log.afterInitialLayout(in: w) {
                    b = CCWindowBox.all(w)
                    log.check(abs((b[3]?.rect.minX ?? -1) - x0) < 0.51, "back", "\(x0)", "\(b[3]?.rect.minX ?? -1)")
                    log.check(b[3] === before, "identity", "the same view", "\(b[3] === before)")
                    for k in [1, 2, 3, 4, 6, 101, 102, 104, 106] {
                        log.check(count.made[k] == 1, "made.\(k)", "1", "\(count.made[k] ?? 0)")
                        log.check(count.appeared[k] == 1, "appeared.\(k)", "1", "\(count.appeared[k] ?? 0)")
                    }
                    log.done()
                }
            }
        }
    }
}

// The same on the very first frame that shows the content, and on every frame while it scrolls.
private struct CCFxPinned: View {
    let count: CCFxCount
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                CCFxCell(key: 1, count: count).visualEffect { e, p in e.offset(x: p.size.width / 4, y: 6) }
                CCFxCell(key: 101, count: count).offset(x: 30, y: 6)
                CCFxCell(key: 5, count: count).visualEffect { e, p in e.offset(y: 300 - p.frame(in: .global).minY) }   // stays at y = 300
                Color.gray.frame(width: 10, height: 2400)
            }.padding(.top, 60)
        }
    }
}
@MainActor private final class CCFxWatch: NSObject {
    let window: UIWindow, seconds: Double, done: ([[Int: CGRect]]) -> Void
    private var rows: [[Int: CGRect]] = []
    private let start = CACurrentMediaTime()
    init(_ w: UIWindow, seconds: Double, done: @escaping ([[Int: CGRect]]) -> Void) {
        window = w; self.seconds = seconds; self.done = done; super.init()
        CADisplayLink(target: self, selector: #selector(tick(_:))).add(to: .main, forMode: .common)
    }
    @objc private func tick(_ link: CADisplayLink) {
        let b = CCWindowBox.all(window).filter { $0.value.window != nil && !$0.value.bounds.isEmpty }.mapValues(\.rect)
        if !b.isEmpty { rows.append(b) }
        if CACurrentMediaTime() - start > seconds { link.invalidate(); done(rows) }
    }
}
@MainActor @_cdecl("cc_selftest_visualfxframes")
public func cc_selftest_visualfxframes() {
    let log = CCRoundLog("visualfxframes", afterHost: true, timeout: 20), count = CCFxCount()
    _ = log.host(CCFxPinned(count: count), staged: true) { w in
        _ = CCFxWatch(w, seconds: 1) { rows in
            let first = rows.first ?? [:]
            log.check(abs((first[1]?.minX ?? -1) - (first[101]?.minX ?? -9)) < 0.51, "first.offset", "\(first[101]?.minX ?? -9)", "\(first[1]?.minX ?? -1)")
            log.check(abs((first[5]?.minY ?? -1) - 300) < 1, "first.pinned", "300", "\(first[5]?.minY ?? -1)")
            guard let s = CCWindowBox.all(w)[5]?.scroll else { log.check(false, "scroll", "a scroll view", "none"); log.done(); return }
            s.setContentOffset(CGPoint(x: 0, y: 500), animated: true)
            _ = CCFxWatch(w, seconds: 1.2) { rows in
                let y = rows.compactMap { $0[5]?.minY }, moved = Set(rows.compactMap { $0[1]?.minY }).count
                log.trace("scroll frames=\(y.count) positions=\(moved) min=\(y.min() ?? -1) max=\(y.max() ?? -1)")
                log.check(moved > 5, "moving", "more than 5 positions", "\(moved)")
                log.check(!y.isEmpty && y.allSatisfy { abs($0 - 300) < 1 }, "pinned", "300 on every frame", "\(y.min() ?? -1)...\(y.max() ?? -1)")
                log.done()
            }
        }
    }
}
#endif
