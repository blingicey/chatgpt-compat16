#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCSettleReport: ObservableObject {
    @Published var inner: Int?
    @Published var outer: Int?
    @Published var command: Int?
    var writes: [Int] = []
}

private struct CCSettleLists: View {
    @ObservedObject var report: CCSettleReport
    private var list: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(0..<20, id: \.self) { i in
                    Text("Row \(i)").frame(height: 40)
                }
            }.scrollTargetLayout()
        }
    }
    var body: some View {
        VStack(spacing: 8) {
            list.frame(height: 120)
                .scrollPosition(id: $report.inner, anchor: .top)
                .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())
            list.frame(height: 124)
                .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())
                .scrollPosition(id: $report.outer, anchor: .top)
            list.frame(height: 128)
                .scrollPosition(id: Binding(get: { report.command }, set: {
                    report.writes.append($0 ?? -1)
                    report.command = $0
                }), anchor: .top)
                .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())
        }
    }
}

// ROW-3. Drive the installed pan callbacks in both modifier orders. Let
// UIKit perform the actual animated settle and SwiftUI supply the row IDs.
@MainActor @_cdecl("cc_selftest_scrollsettle")
public func cc_selftest_scrollsettle() {
    let log = CCRoundLog("scrollsettle", afterHost: true), report = CCSettleReport()
    _ = log.host(CCSettleLists(report: report), staged: true) { window in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            log.afterInitialLayout(in: window) {
                var hooks = [CCScrollHook]()
                @MainActor func collect(_ v: UIView) {
                    if let p = v as? CCScrollProbeView, !p.hook.onPhase.isEmpty {
                        hooks.append(p.hook)
                    }
                    v.subviews.forEach { collect($0) }
                }
                collect(window)
                let lists = hooks.compactMap { $0.scrollView }
                guard let a = lists.first(where: { $0.bounds.height == 120 }),
                      let b = lists.first(where: { $0.bounds.height == 124 }),
                      let c = lists.first(where: { $0.bounds.height == 128 }) else {
                    log.check(false, "lists", "three attached lists", "\(lists.count)")
                    log.done()
                    return
                }
                let observations = [a,b,c].map { list in
                    list.observe(\.contentOffset, options: [.new, .old]) { view, change in
                        guard change.newValue != change.oldValue else { return }
                        fputs("[GPTCompat16][settle] list=\(view.bounds.height) y=\(view.contentOffset.y)\n", stderr)
                    }
                }
                @MainActor func phase(_ s: UIScrollView, _ next: CCScrollPhase) {
                    log.trace("list=\(s.bounds.height) phase=\(next) y=\(s.contentOffset.y)")
                    let old: CCScrollPhase = next == .idle ? .interacting : .idle
                    let ctx = CCScrollPhaseChangeContext(_geometry: CCScrollGeometry(s), _velocity: .zero)
                    for h in hooks where h.scrollView === s {
                        h.onPhase.forEach { $0(old, next, ctx) }
                    }
                    if next == .interacting { ccBeginScrollTest(window, s) }
                }
                @MainActor func move(_ s: UIScrollView, _ y: CGFloat) {
                    s.setContentOffset(CGPoint(x: 0, y: y), animated: false)
                }
                @MainActor func aligned(_ name: String, _ s: UIScrollView, _ value: Int?, _ row: Int) {
                    let y = s.contentOffset.y
                    log.check(abs(y - CGFloat(40 * row)) < 1 && value == row,
                              name, "aligned row \(row)", "y=\(y) id=\(value ?? -1)")
                }
                phase(a, .interacting)
                phase(b, .interacting)
                move(a, 150)
                move(b, 234)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    log.check(report.inner == 3 && report.outer == 5, "drag", "3,5",
                              "\(report.inner ?? -1),\(report.outer ?? -1)")
                    phase(a, .idle)
                    phase(b, .idle)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        aligned("inner", a, report.inner, 4)
                        aligned("outer", b, report.outer, 6)
                        log.check(report.command == nil && report.writes.isEmpty && abs(c.contentOffset.y) < 1,
                                  "unrelated", "untouched", "y=\(c.contentOffset.y) writes=\(report.writes)")
                        // A later, external move must not be reported as part
                        // of the completed user gesture.
                        move(b, 290)
                        phase(c, .interacting)
                        move(c, 312)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                            log.check(report.command == 7, "lastDrag", "7", "\(report.command ?? -1)")
                            phase(c, .idle)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                report.writes = []
                                report.command = 12
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                                    log.check(report.command == 12 && report.writes.isEmpty,
                                              "command", "12 and no stale write",
                                              "id=\(report.command ?? -1) writes=\(report.writes)")
                                    log.check(report.outer == 6 && abs(b.contentOffset.y - 290) < 1,
                                              "external", "6 and y=290",
                                              "id=\(report.outer ?? -1) y=\(b.contentOffset.y)")
                                    observations.forEach { $0.invalidate() }
                                    log.done()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
#endif
