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

private final class CCStackReport: ObservableObject {
    var snapshots: [[Int]] = []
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
                steps[index]()
                if index + 1 < steps.count {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) { run(index + 1) }
                }
            }
            log.afterInitialLayout(in: window) { run(0) }
        }
    }
}
#endif
