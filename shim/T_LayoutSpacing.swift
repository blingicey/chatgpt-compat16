#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// CGF 3cec380 selects custom(0) on a plain list. With empty headers and
// footers the first item in the next section should follow the previous
// item like two adjacent rows in a plain list.
private struct CCPlainSections: View {
    private func row(_ i: Int) -> some View {
        Color.blue.frame(height: 36).background(CCWindowMark(i))
            .listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
    }
    var body: some View {
        VStack(spacing: 24) {
            List {
                CCSection { row(1) }
                CCSection { row(2) }
                CCSection { row(3) }
            }.listStyle(.plain).listRowSpacing(0)
                .listSectionSpacing(CCListSectionSpacing.custom(0))
                .frame(width: 300, height: 232)
            List {
                row(11)
                row(12)
                row(13)
            }.listStyle(.plain).listRowSpacing(0)
                .frame(width: 300, height: 232)
        }.environment(\.defaultMinListRowHeight, 36)
    }
}
@MainActor @_cdecl("cc_selftest_layoutspacing")
public func cc_selftest_layoutspacing() {
    let log = CCRoundLog("layoutspacing", afterHost: true, timeout: 90)
    _ = log.host(CCPlainSections(), staged: true) { w in
        log.afterInitialLayout(in: w) {
            let boxes = CCWindowBox.all(w)
            for i in 1...3 {
                ccCompareWindow(log, "plain.\(i)", boxes[i]?.rect, boxes[10+i]?.rect, dy: -256)
            }
            log.done()
        }
    }
}
#endif
