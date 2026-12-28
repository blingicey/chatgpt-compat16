#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// A pager whose width changes, as when the phone is turned. The expected offsets are what an unmodified iOS 18 gives for
// the same views (native/PagerRotate.swift on branch wip/native-scroll).
private final class CCTurnModel: ObservableObject { @Published var id: Int?; init(_ i: Int?) { id = i } }
private struct CCTurnPager: View {
    let target: Bool, position: Bool, aligned: Bool
    @ObservedObject var model: CCTurnModel
    private var row: some View {
        LazyHStack(spacing: 0) {
            ForEach(0..<12, id: \.self) { i in Color.orange.frame(height: 80).containerRelativeFrame(.horizontal).background(CCWindowMark(i)) }
        }
    }
    @ViewBuilder private var scroll: some View {
        let s = ScrollView(.horizontal) { if target { row.scrollTargetLayout() } else { row } }
        if aligned { s.scrollTargetBehavior(CCViewAlignedScrollTargetBehavior()) } else { s.scrollTargetBehavior(CCPagingScrollTargetBehavior()) }
    }
    var body: some View { if position { scroll.scrollPosition(id: $model.id) } else { scroll } }
}
@MainActor private func ccTurnScroll(_ v: UIView) -> UIScrollView? {
    if let s = v as? UIScrollView { return s }
    for c in v.subviews { if let s = ccTurnScroll(c) { return s } }
    return nil
}

@MainActor @_cdecl("cc_selftest_pagerturn")
public func cc_selftest_pagerturn() {
    let log = CCRoundLog("pagerturn", afterHost: true, timeout: 45)
    // name, pager, offsets on iOS 18: at 300 points, at 700, back at 300
    let cases: [(String, CCTurnPager, [CGFloat])] = [
        ("start", CCTurnPager(target: true, position: true, aligned: false, model: .init(3)), [900, 2100, 900]),
        ("set", CCTurnPager(target: true, position: true, aligned: false, model: .init(nil)), [900, 2100, 900]),
        ("aligned", CCTurnPager(target: true, position: true, aligned: true, model: .init(nil)), [900, 2100, 900]),
        ("unmarked", CCTurnPager(target: false, position: true, aligned: false, model: .init(nil)), [900, 900, 900]),
        ("unbound", CCTurnPager(target: true, position: false, aligned: false, model: .init(nil)), [900, 900, 900]),
    ]
    guard let w = log.host(EmptyView(), staged: true, ready: { _ in }) else { return }
    @MainActor func run(_ i: Int) {
        guard i < cases.count else { log.done(); return }
        let (name, pager, want) = cases[i], box = UIViewController(), host = UIHostingController(rootView: pager)
        w.rootViewController = box
        box.addChild(host); host.view.frame = CGRect(x: 0, y: 100, width: 300, height: 200); box.view.addSubview(host.view); host.didMove(toParent: box)
        @MainActor func look(_ step: String, _ k: Int, _ width: CGFloat) {
            let s = ccTurnScroll(host.view), x = s?.contentOffset.x ?? -1
            log.check(abs(x - want[k]) < 0.6 && s?.bounds.width == width, "\(name).\(step)", "\(want[k]) in \(width)", "\(x) in \(s?.bounds.width ?? -1) of \(s?.contentSize.width ?? -1)")
        }
        @MainActor func turn(_ step: String, _ k: Int, _ width: CGFloat, _ next: @escaping @MainActor () -> Void) {
            var seen: [CGFloat] = []
            let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.beforeWaiting, .exit]).rawValue, true, 2_000_001) { _, _ in
                MainActor.assumeIsolated { if let x = ccTurnScroll(host.view)?.contentOffset.x { seen.append(x) } }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
            if k == 1 { UIView.animate(withDuration: 0.3) { host.view.frame.size.width = width; host.view.layoutIfNeeded() } }
            else { host.view.frame.size.width = width; host.view.layoutIfNeeded() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                CFRunLoopObserverInvalidate(o)
                look(step, k, width)
                // The very first commit already shows the page, as on iOS 18.
                log.check(seen.first.map { abs($0 - want[k]) < 0.6 } ?? false, "\(name).\(step).first", "\(want[k])", "\(seen.prefix(6))")
                if pager.position { log.check(pager.model.id == 3, "\(name).\(step).id", "3", "\(String(describing: pager.model.id))") }
                next()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if pager.position { if pager.model.id == nil { pager.model.id = 3 } }
            else { ccTurnScroll(host.view)?.setContentOffset(CGPoint(x: 900, y: 0), animated: false) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                look("before", 0, 300)
                turn("wide", 1, 700) { turn("back", 2, 300) { run(i + 1) } }
            }
        }
    }
    log.afterInitialLayout(in: w) { run(0) }
}
#endif
