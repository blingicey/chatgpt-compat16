#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Count actual frame conversions for just this fixture's scroll view.
@MainActor private enum CCMeasureCounter {
    static weak var owner: UIScrollView?
    static var total = 0
}

@MainActor func ccCountScrollMeasurement(_ s: UIScrollView) {
    if s === CCMeasureCounter.owner { CCMeasureCounter.total += 1 }
}

private final class CCMeasuredRows: ObservableObject {
    @Published var ids = Array(0..<12)
    var snapshots: [[Int]] = []
}

private struct CCMeasureScreen: View {
    @ObservedObject var rows: CCMeasuredRows
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(rows.ids, id: \.self) { id in
                    // A wider label must not resize the content in the
                    // replacement test. Only the row ID should change.
                    Text("Row \(id)").frame(width: 180, height: 40)
                }
            }.scrollTargetLayout()
        }
        .frame(width: 180, height: 160)
        .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) {
            rows.snapshots.append($0)
        }
    }
}

@MainActor @_cdecl("cc_selftest_scrollmeasure")
public func cc_selftest_scrollmeasure() {
    let log = CCRoundLog("scrollmeasure", afterHost: true), rows = CCMeasuredRows()
    _ = log.host(CCMeasureScreen(rows: rows), staged: true) { w in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            log.afterInitialLayout(in: w) {
                guard let s = CCRoundLog.find(UIScrollView.self, in: w) else {
                    log.check(false, "list", "UIScrollView", "missing")
                    log.done()
                    return
                }
                CCMeasureCounter.owner = s
                CCMeasureCounter.total = 0
                let initial = rows.snapshots.last ?? []
                log.check(initial == [0,1,2,3], "initial", "rows 0...3", "\(initial)")

                // UIKit can notify KVO even when its final values didn't
                // change. Deliver the notifications without writing geometry.
                @MainActor func idle(_ label: String, then next: @escaping @MainActor () -> Void) {
                    let old = CCScrollGeometry(s), callbacks = rows.snapshots.count
                    let start = CCMeasureCounter.total
                    for key in ["contentOffset", "bounds", "contentSize"] {
                        s.willChangeValue(forKey: key)
                        s.didChangeValue(forKey: key)
                    }
                    log.afterInitialLayout(in: w) {
                        let count = CCMeasureCounter.total - start
                        log.check(old == CCScrollGeometry(s) && callbacks == rows.snapshots.count && count == 0,
                                  label, "no measurements or callbacks at rest",
                                  "measures=\(count) callbacks=\(rows.snapshots.count - callbacks)")
                        next()
                    }
                }
                idle("idle") {
                    let beforeMove = CCMeasureCounter.total
                    s.setContentOffset(CGPoint(x: 0, y: 160), animated: false)
                    log.afterInitialLayout(in: w) {
                        let count = CCMeasureCounter.total - beforeMove, visible = rows.snapshots.last ?? []
                        log.check(count > 0 && visible == [4,5,6,7], "moved", "new measurements, rows 4...7",
                                  "measures=\(count) ids=\(visible)")
                        idle("settled") {
                            // Replace a visible row without changing the viewport
                            // or content size. The new ID still needs a sample.
                            let old = CCScrollGeometry(s), start = CCMeasureCounter.total
                            rows.ids[6] = 99
                            log.afterInitialLayout(in: w) {
                                let count = CCMeasureCounter.total - start, ids = rows.snapshots.last ?? []
                                log.check(old == CCScrollGeometry(s) && count > 0 && ids == [4,5,99,7],
                                          "replaced", "same geometry, new row 99",
                                          "measures=\(count) ids=\(ids) size=\(old.contentSize)->\(s.contentSize) y=\(old.contentOffset.y)->\(s.contentOffset.y)")
                                CCMeasureCounter.owner = nil
                                log.done()
                            }
                        }
                    }
                }
            }
        }
    }
}
#endif
