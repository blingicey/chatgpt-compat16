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
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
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
}
#endif
