#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCRows: ObservableObject {
    @Published var count = 60
    @Published var growth: CGFloat = 0
    @Published var position = CCScrollPosition(idType: Int.self)
    @Published var inset: CGFloat = 0
    @Published var keyboard: CGFloat = 0
    var reported: CGPoint?
    var callbacks = 0
    var tailVisible: Bool?
}

private struct CCChatList: View {
    @ObservedObject var rows: CCRows
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<rows.count, id: \.self) { i in
                    Text("Row \(i)").frame(height: 48).id(i)
                }
                Color.gray.frame(height: 72 + rows.growth)
                    .onScrollVisibilityChange(threshold: 0.2) { rows.tailVisible = $0 }
            }.scrollTargetLayout(isEnabled: true)
        }
        .defaultScrollAnchor(.bottom)
        .scrollPosition($rows.position, anchor: .top)
        .onScrollGeometryChange(for: CGPoint.self, of: { (g: CCScrollGeometry) in g.contentOffset }) { _, p in
            rows.reported = p
            rows.callbacks += 1
        }
        .contentMargins(.bottom, rows.inset, for: CCContentMarginPlacement.scrollContent)
        .padding(.bottom, rows.keyboard)
    }
}

@MainActor @_cdecl("cc_selftest_scroll")
public func cc_selftest_scroll() {
    // UIKit may block for seconds just creating the empty simulator window.
    // Start the 7.7 s budget immediately before assigning the actual content.
    let log = CCRoundLog("scroll", afterHost: true), rows = CCRows()
    _ = log.host(CCChatList(rows: rows), staged: true) { window in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            guard !window.isHidden else { return }
            test(window)
        }
    }
    @MainActor func test(_ window: UIWindow) {
        log.trace("find")
        guard let s = CCRoundLog.find(UIScrollView.self, in: window) else {
            log.check(false, "scrollView", "UIScrollView", "none")
            log.done()
            return
        }
        var oldHeight: CGFloat = 0, oldViewport: CGFloat = 0
        let initialInset = s.contentInset.bottom
        var manual: CGFloat = 0
        let origin = DispatchTime.now().uptimeNanoseconds
        // Record the real UIKit sequence for this test window only. Capture
        // the KVO delivery time, not the time of a later main-queue block.
        let watches = [
            s.observe(\.contentOffset, options: [.old, .new]) { _, change in
                guard let p = change.newValue, p != change.oldValue else { return }
                let ms = (DispatchTime.now().uptimeNanoseconds - origin) / 1_000_000
                fputs("[GPTCompat16][selftest:scroll] offset +\(ms)ms y=\(p.y)\n", stderr)
            },
            s.observe(\.contentSize, options: [.old, .new]) { _, change in
                guard let size = change.newValue, size != change.oldValue else { return }
                let ms = (DispatchTime.now().uptimeNanoseconds - origin) / 1_000_000
                fputs("[GPTCompat16][selftest:scroll] size +\(ms)ms h=\(size.height)\n", stderr)
            }
        ]
        @MainActor func bottom() -> CGFloat { s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height }
        @MainActor func atEnd(_ name: String, _ extra: Bool = true) {
            log.check(bottom() > 500 && abs(s.contentOffset.y - bottom()) < 3 && extra, name,
                      "y=\(bottom()) and expected size change",
                      "y=\(s.contentOffset.y) end=\(bottom()) size=\(s.contentSize.height) bounds=\(s.bounds.height) inset=\(s.contentInset.bottom)")
        }
        @MainActor func manualMove() {
            manual = max(100, bottom() - 430)
            s.setContentOffset(CGPoint(x: 0, y: manual), animated: false)
        }
        @MainActor func checkID(_ id: String) {
            let expected = CGFloat(15 * 48) - s.adjustedContentInset.top
            log.check(abs(s.contentOffset.y - expected) < 4, id, "y=\(expected)", "y=\(s.contentOffset.y)")
        }
        let steps: [@MainActor () -> Void] = [
            {
                atEnd("initial")
                oldHeight = s.contentSize.height
                rows.count += 3
            }, {
                atEnd("append", s.contentSize.height > oldHeight + 120)
                oldHeight = s.contentSize.height
                rows.growth += 140
            }, {
                atEnd("grow", s.contentSize.height > oldHeight + 110)
                oldViewport = s.bounds.height
                rows.keyboard = 130
            }, {
                atEnd("keyboard", s.bounds.height < oldViewport - 100)
                rows.keyboard = 0
            }, {
                atEnd("restore", abs(s.bounds.height - oldViewport) < 2)
                rows.inset = 36
            }, {
                atEnd("margin", abs(s.contentInset.bottom - initialInset - 36) < 2)
                manualMove()
            }, {
                rows.count += 3
            }, {
                log.check(abs(s.contentOffset.y - manual) < 3, "manual", "y=\(manual)", "y=\(s.contentOffset.y)")
                log.check(rows.tailVisible == false, "hidden", "false", "\(String(describing: rows.tailVisible))")
                rows.position = CCScrollPosition(id: 15, anchor: .top)
            }, {
                checkID("id1")
                manualMove()
            }, {
                rows.position = CCScrollPosition(id: 15, anchor: .top)
            }, {
                checkID("id2")
                rows.position.scrollTo(edge: .bottom)
            }, {
                atEnd("edge1")
                manualMove()
            }, {
                rows.position.scrollTo(edge: .bottom)
            }, {
                atEnd("edge2")
                let last = rows.reported?.y ?? -9999
                log.check(rows.callbacks >= 3 && abs(last - s.contentOffset.y) < 2, "geometry",
                          "y=\(s.contentOffset.y)", "y=\(last) events=\(rows.callbacks)")
                log.check(rows.tailVisible == true, "visible", "true", "\(String(describing: rows.tailVisible))")
                log.done()
            }
        ]
        // Schedule relative to the preceding mutation. If a busy main queue
        // delays an absolute timer, two already-expired timers can otherwise
        // check the old layout and submit the next command in the same frame.
        @MainActor func run(_ n: Int) {
            guard !window.isHidden, n < steps.count else { return }
            let ms = (DispatchTime.now().uptimeNanoseconds - origin) / 1_000_000
            fputs("[GPTCompat16][selftest:scroll] step=\(n) +\(ms)ms\n", stderr)
            withExtendedLifetime(watches) { steps[n]() }
            if n + 1 < steps.count {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                    // The append can commit on the same main-loop turn as
                    // this timer. Allow presentation before the one sample.
                    if n == 0 { log.afterInitialLayout(in: window) { run(n + 1) } }
                    else { run(n + 1) }
                }
            }
        }
        log.afterInitialLayout(in: window) { run(0) }
    }
}

private final class CCEdgeModel: ObservableObject {
    @Published var position = CCScrollPosition(idType: Int.self, edge: .bottom)
    @Published var growth: CGFloat = 0
    @Published var inset: CGFloat = 0
    @Published var keyboard: CGFloat = 0
}

private struct CCEdgeScreen: View {
    @ObservedObject var model: CCEdgeModel
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<48, id: \.self) { row in
                    Text("Variable \(row)").frame(height: CGFloat(44 + (row % 3) * 8))
                }
                Color.gray.frame(height: 64 + model.growth)
            }
        }
        .scrollPosition($model.position, anchor: nil)
        .contentMargins(.bottom, model.inset, for: CCContentMarginPlacement.scrollContent)
        .padding(.bottom, model.keyboard)
    }
}

// No defaultScrollAnchor: only the persistent edge request can correct
// previously estimated geometry. A point request must cancel that behaviour.
@MainActor @_cdecl("cc_selftest_edgehold")
public func cc_selftest_edgehold() {
    let log = CCRoundLog("edgehold", afterHost: true), model = CCEdgeModel()
    _ = log.host(CCEdgeScreen(model: model), staged: true) { window in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            guard let s = CCRoundLog.find(UIScrollView.self, in: window) else {
                log.check(false, "view", "UIScrollView", "missing")
                log.done()
                return
            }
            var h: CGFloat = 0, viewport: CGFloat = 0, inset: CGFloat = 0
            @MainActor func check(_ name: String, _ changed: Bool) {
                let target = s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height
                log.check(target > 500 && abs(target - s.contentOffset.y) < 3 && changed,
                          name, "pinned after resize", "y=\(s.contentOffset.y) end=\(target) h=\(s.contentSize.height) viewport=\(s.bounds.height) inset=\(s.adjustedContentInset.bottom)")
            }
            let steps: [@MainActor () -> Void] = [
                {
                    check("initial", true)
                    h = s.contentSize.height
                    model.growth = 144
                }, {
                    check("rowGrowth", s.contentSize.height > h + 120)
                    viewport = s.bounds.height
                    model.keyboard = 120
                }, {
                    check("viewport", s.bounds.height < viewport - 110)
                    inset = s.adjustedContentInset.bottom
                    model.inset = 54
                }, {
                    check("inset", s.adjustedContentInset.bottom > inset + 46)
                    model.position.scrollTo(y: 220)
                }, {
                    log.check(abs(s.contentOffset.y - 220) < 3, "replace", "220", "\(s.contentOffset.y)")
                    s.setContentOffset(CGPoint(x: 0, y: 360), animated: false)
                    model.keyboard = 60
                }, {
                    log.check(abs(s.contentOffset.y - 360) < 3, "oneShot", "360", "\(s.contentOffset.y)")
                    model.position.scrollTo(edge: .bottom)
                }, {
                    check("rearm", true)
                    @MainActor func beginScroll(_ view: UIView) {
                        if let probe = view as? CCScrollProbeView, probe.hook.scrollView === s {
                            probe.hook.onUserScroll.forEach { $0() }
                        }
                        for child in view.subviews { beginScroll(child) }
                    }
                    beginScroll(window)
                    s.setContentOffset(CGPoint(x: 0, y: 328), animated: false)
                    model.keyboard = 0
                }, {
                    log.check(model.position.isPositionedByUser && model.position.edge == nil &&
                              abs(s.contentOffset.y - 328) < 3, "release", "328 after user scroll",
                              "user=\(model.position.isPositionedByUser) y=\(s.contentOffset.y)")
                    ccTestEdgeFlights(in: window, log: log)
                }
            ]
            @MainActor func run(_ index: Int) {
                guard !window.isHidden else { return }
                steps[index]()
                if index + 1 < steps.count {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.44) { run(index + 1) }
                }
            }
            log.afterInitialLayout(in: window) { run(0) }
        }
    }
}

// Use fixed-height content so lazy estimates and a default anchor cannot
// move the list for us. Only the second list resizes during UIKit's flight.
private struct CCFlightList: View {
    @ObservedObject var model: CCEdgeModel
    var body: some View {
        ScrollView { Color.blue.frame(height: 1320 + model.growth) }
            .scrollPosition($model.position, anchor: nil)
            .animation(.linear(duration: 0.35), value: model.position)
    }
}

@MainActor private func ccTestEdgeFlights(in window: UIWindow, log: CCRoundLog) {
    let steady = CCEdgeModel(), growing = CCEdgeModel()
    steady.position = CCScrollPosition(idType: Never.self)
    growing.position = CCScrollPosition(idType: Never.self)
    window.rootViewController = UIHostingController(rootView: VStack {
        CCFlightList(model: steady).frame(height: 180)
        CCFlightList(model: growing).frame(height: 200)
    })
    log.afterInitialLayout(in: window) {
        @MainActor func list(_ height: CGFloat, in v: UIView) -> UIScrollView? {
            if let s = v as? UIScrollView, s.bounds.height == height { return s }
            for child in v.subviews {
                if let s = list(height, in: child) { return s }
            }
            return nil
        }
        guard let a = list(180, in: window), let b = list(200, in: window) else {
            log.check(false, "flights", "two scroll views", "missing")
            log.done()
            return
        }
        @MainActor func end(_ s: UIScrollView) -> CGFloat {
            s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height
        }
        let startA = a.contentOffset.y, startB = b.contentOffset.y
        let targetA = end(a), targetB = end(b)
        var midA: CGFloat?, midB: CGFloat?, resizedAt: CGFloat?
        let watches = [
            a.observe(\.contentOffset) { s, _ in
                let y = s.contentOffset.y
                if midA == nil, y > startA + 2, y < targetA - 2 { midA = y }
            },
            b.observe(\.contentOffset) { s, _ in
                let y = s.contentOffset.y
                if midB == nil, y > startB + 2, y < targetB - 2 {
                    midB = y
                    DispatchQueue.main.async { growing.growth = 128 }
                }
            },
            b.observe(\.contentSize) { s, _ in
                if resizedAt == nil, s.contentSize.height > 1440 { resizedAt = s.contentOffset.y }
            }
        ]
        withAnimation(.linear(duration: 0.35)) {
            steady.position.scrollTo(edge: .bottom)
            growing.position.scrollTo(edge: .bottom)
        }
        @MainActor func atBottom(_ s: UIScrollView, _ name: String, _ expected: CGFloat) {
            log.check(abs(end(s) - expected) < 2 && abs(s.contentOffset.y - expected) < 2,
                      name, "\(expected)", "y=\(s.contentOffset.y) end=\(end(s))")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard !window.isHidden else { return }
            watches.forEach { $0.invalidate() }
            log.check(midA != nil && midB != nil && (resizedAt ?? targetB) < targetB - 2 &&
                      (resizedAt ?? startB) > startB + 2, "flight",
                      "two animations, second resized before landing",
                      "mid=\(midA ?? -1),\(midB ?? -1) resize=\(resizedAt ?? -1) oldEnd=\(targetB)")
            atBottom(a, "landed", targetA)
            atBottom(b, "inFlightGrowth", targetB + 128)
            steady.growth = 96
            log.afterInitialLayout(in: window) {
                atBottom(a, "followFirst", targetA + 96)
                steady.growth += 112
                log.afterInitialLayout(in: window) {
                    atBottom(a, "followSecond", targetA + 208)
                    log.done()
                }
            }
        }
    }
}
#endif
