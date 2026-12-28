#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCTargetReport {
    var snapshots = [[Int]]()
}
private struct CCTargetScreen: View {
    let report: CCTargetReport
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<30, id: \.self) { row in
                    Text("Row \(row)").frame(height: 48)
                }.scrollTargetLayout()
            }
        }
        .frame(height: 192)
        .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) { ids in
            report.snapshots.append(ids)
        }
    }
}

@MainActor @_cdecl("cc_selftest_targets")
public func cc_selftest_targets() {
    let log = CCRoundLog("targets"), report = CCTargetReport()
    guard let w = log.host(CCTargetScreen(report: report)) else { return }
    // The first report comes with the first layout, which can take longer than a fixed wait on a slow machine.
    // It must come by itself, before anything scrolls.
    @MainActor func first(_ tries: Int) {
        if report.snapshots.isEmpty, tries > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { first(tries - 1) }
            return
        }
        let start = report.snapshots.last ?? []
        log.check(start == [0, 1, 2, 3], "first", "[0, 1, 2, 3]", "\(start)")
        guard let scroll = CCRoundLog.find(UIScrollView.self, in: w) else {
            log.check(false, "second", "UIScrollView", "none")
            log.done()
            return
        }
        scroll.setContentOffset(CGPoint(x: 0, y: 480 - scroll.adjustedContentInset.top), animated: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
            let end = report.snapshots.last ?? []
            log.check(end == [10, 11, 12, 13], "second", "[10, 11, 12, 13]", "\(end)")
            log.done()
        }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { first(20) }
}

private final class CCStackReport: ObservableObject {
    var snapshots: [[Int]] = [] {
        didSet {
            let elapsed = (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            fputs("[GPTCompat16][selftest:stackids] rows=\(snapshots.last ?? []) elapsed=\(elapsed)ms\n", stderr)
        }
    }
    private let start = DispatchTime.now().uptimeNanoseconds
    @Published var selected: Int?
    @Published var position = CCScrollPosition(idType: Int.self)
}
private struct CCStackScreen: View {
    @ObservedObject var report: CCStackReport
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(0..<30, id: \.self) { row in
                    Text("Item \(row)").frame(height: 48)
                }
            }.scrollTargetLayout()
        }
        .frame(height: 192)
        .scrollPosition(id: $report.selected, anchor: .top)
        .scrollPosition($report.position, anchor: .top)
        .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) { ids in
            report.snapshots.append(ids)
        }
    }
}

@MainActor @_cdecl("cc_selftest_stackids")
public func cc_selftest_stackids() {
    let log = CCRoundLog("stackids", afterHost: true), report = CCStackReport()
    // Record only the layout of synthetic stacks when diagnosing SDK drift.
    @MainActor func shape<V>(_ value: V) {
        for field in Mirror(reflecting: value).children {
            let parts = Mirror(reflecting: field.value).children.map { $0.label ?? "_" }
            log.trace("\(String(describing: V.self).prefix(16)) \(field.label ?? "_") \(String(describing: type(of: field.value)).prefix(36)) \(parts)")
        }
    }
    shape(LazyVStack(spacing: 0) { Text("A") })
    shape(VStack(spacing: 0) { Text("A") })
    shape(LazyHStack(spacing: 0) { Text("A") })
    shape(HStack(spacing: 0) { Text("A") })
    _ = log.host(CCStackScreen(report: report), staged: true) { window in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            guard let s = CCRoundLog.find(UIScrollView.self, in: window) else {
                log.check(false, "view", "UIScrollView", "missing")
                log.done()
                return
            }
            @MainActor func visible(_ rows: [Int], _ step: String) {
                let actual = report.snapshots.last ?? []
                log.check(actual == rows, step, "\(rows)", "\(actual)")
            }
            let steps: [@MainActor () -> Void] = [
                {
                    visible([0, 1, 2, 3], "first")
                    ccBeginScrollTest(window, s)
                    s.setContentOffset(CGPoint(x: 0, y: 494 - s.adjustedContentInset.top), animated: false)
                }, {
                    visible([10, 11, 12, 13], "second")
                    log.check(report.selected == 10, "id", "10", "\(String(describing: report.selected))")
                    let typed = report.position.viewID(type: Int.self)
                    log.check(typed == 10 && (report.position.viewID as? Int) == 10,
                              "viewID", "10", "\(String(describing: typed))")
                    let y = s.contentOffset.y + s.adjustedContentInset.top
                    log.check(abs(y - 494) < 3, "noEcho", "494", "\(y)")
                    report.selected = 18
                }, {
                    let y = s.contentOffset.y + s.adjustedContentInset.top
                    log.check(abs(y - 864) < 3, "command", "864", "\(y)")
                    visible([18, 19, 20, 21], "third")
                    log.done()
                }
            ]
            @MainActor func run(_ index: Int) {
                guard !window.isHidden else { return }
                log.trace("step=\(index)")
                steps[index]()
                if index + 1 < steps.count {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) {
                        if index == 1 {
                            // The command can complete on the same main-queue
                            // turn as this timer. Sample after presentation.
                            log.afterInitialLayout(in: window) { run(2) }
                        } else { run(index + 1) }
                    }
                }
            }
            log.afterInitialLayout(in: window) { run(0) }
        }
    }
}

private final class CCTargetMotionReport {
    var horizontal: [Int] = [], lazy: [Int] = [], vertical: [Int] = []
    var calls: [(CGFloat, CGFloat, CGFloat)] = []
}
private struct CCTrialBehavior: CCScrollTargetBehavior {
    let report: CCTargetMotionReport
    func updateTarget(_ target: inout CCScrollTarget, context: TargetContext) {
        report.calls.append((context.originalTarget.rect.minY, target.rect.minY, context.velocity.dy))
        target.rect.origin.y = 144
    }
}
private struct CCTargetMotionScreen: View {
    let report: CCTargetMotionReport
    var body: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(0..<12, id: \.self) { _ in Color.gray.frame(width: 44, height: 40) }
                }.scrollTargetLayout()
            }.frame(width: 192, height: 40)
                .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) { report.horizontal = $0 }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 4) {
                    ForEach(0..<12, id: \.self) { _ in Color.gray.frame(width: 44, height: 40) }
                }.scrollTargetLayout()
            }.frame(width: 192, height: 40)
                .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())
                .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) { report.lazy = $0 }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(0..<12, id: \.self) { _ in Color.gray.frame(width: 40, height: 44) }
                }.scrollTargetLayout()
            }.frame(width: 40, height: 192)
                .scrollTargetBehavior(CCTrialBehavior(report: report))
                .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) { report.vertical = $0 }
        }
    }
}

// Drive the attached hook's phase callbacks rather than synthetic UIKit touches.
// This tests modifier wiring, the real row frames, current geometry and offsets.
@MainActor @_cdecl("cc_selftest_targetmotion")
public func cc_selftest_targetmotion() {
    let log = CCRoundLog("targetmotion", afterHost: true), report = CCTargetMotionReport()
    _ = log.host(CCTargetMotionScreen(report: report), staged: true) { window in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            log.afterInitialLayout(in: window) {
                let first = [0, 1, 2, 3]
                log.check(report.horizontal == first, "hstack", "\(first)", "\(report.horizontal)")
                log.check(report.lazy == first, "lazyh", "\(first)", "\(report.lazy)")
                log.check(report.vertical == first, "vstack", "\(first)", "\(report.vertical)")
                var hooks = [CCScrollHook]()
                @MainActor func find(_ v: UIView) {
                    if let p = v as? CCScrollProbeView, p.hook.scrollView != nil,
                       !p.hook.onPhase.isEmpty { hooks.append(p.hook) }
                    for c in v.subviews { find(c) }
                }
                find(window)
                @MainActor func drive(_ new: CCScrollPhase) {
                    for h in hooks {
                        guard let s = h.scrollView else { continue }
                        let vertical = s.contentSize.height > s.bounds.height
                        let velocity = vertical ? CGVector(dx: 0, dy: 110) : CGVector(dx: 110, dy: 0)
                        let context = CCScrollPhaseChangeContext(_geometry: CCScrollGeometry(s), _velocity: velocity)
                        let old: CCScrollPhase = new == .idle ? .interacting : .idle
                        h.onPhase.forEach { $0(old, new, context) }
                        if new == .interacting {
                            s.setContentOffset(vertical ? CGPoint(x: 0, y: 62) : CGPoint(x: 62, y: 0), animated: false)
                        }
                    }
                }
                drive(.interacting)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    drive(.idle)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        let views = hooks.compactMap { $0.scrollView }
                        let x = views.first { $0.contentSize.width > $0.bounds.width }?.contentOffset.x ?? -1
                        let y = views.first { $0.contentSize.height > $0.bounds.height }?.contentOffset.y ?? -1
                        log.check(abs(x - 48) < 3, "aligned", "48", "\(x)")
                        let call = report.calls.first
                        log.check(report.calls.count == 1 && abs(call?.0 ?? 999) < 3 &&
                                  abs((call?.1 ?? 0) - 62) < 3 && call?.2 == 110 && abs(y - 144) < 3,
                                  "custom", "0 -> 62 -> 144", "y=\(y) calls=\(report.calls)")
                        log.done()
                    }
                }
            }
        }
    }
}
#endif
