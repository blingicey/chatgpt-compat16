#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private struct CCFrameAxes: View {
    @ViewBuilder private func lane(_ control: Bool) -> some View {
        let k = control ? 100 : 0
        let strip = ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    let tile = Color.teal.frame(height: 26).background(CCWindowMark(k+i))
                    if control { tile.frame(width: 168) }
                    else { tile.containerRelativeFrame(.horizontal) { l, _ in l * 0.7 } }
                }
            }
        }
        Group {
            if control {
                strip.safeAreaInset(edge: .leading, spacing: 0) { Color.clear.frame(width: 12, height: 0) }
                     .safeAreaInset(edge: .trailing, spacing: 0) { Color.clear.frame(width: 12, height: 0) }
            } else {
                strip.contentMargins(.horizontal, 12, for: CCContentMarginPlacement.scrollContent)
            }
        }.frame(width: 264, height: 42)
        ScrollView {
            let item = Color.gray.frame(width: 42, height: 16).background(CCWindowMark(k+3))
            if control { item.frame(width: 210, height: 64, alignment: .top).background(CCWindowMark(k+4)) }
            else {
                item.containerRelativeFrame([.horizontal,.vertical], alignment: .top)
                    .background(CCWindowMark(k+4))
            }
        }.frame(width: 210, height: 64)
        ScrollView {
            let item = Color.blue.frame(width: 64, height: 18).background(CCWindowMark(k+5))
            if control { item.frame(height: 60, alignment: .bottom) }
            else { item.containerRelativeFrame(.vertical, alignment: .bottom) { l, _ in l * 0.75 } }
        }.frame(width: 210, height: 80)
        // A cross-axis fixedSize must not become a fixed point iteration.
        ScrollView(.horizontal, showsIndicators: false) {
            let item = Color.blue.frame(width: 70, height: 30)
            if control { item.background(CCWindowMark(k+6)) }
            else {
                item.containerRelativeFrame([], alignment: .top).background(CCWindowMark(k+6))
            }
        }.fixedSize(horizontal: false, vertical: true).frame(width: 210, height: 34)
    }
    var body: some View {
        VStack(spacing: 6) { lane(false); lane(true) }
    }
}

@MainActor @_cdecl("cc_selftest_layoutaxes")
public func cc_selftest_layoutaxes() {
    let log = CCRoundLog("layoutaxes", afterHost: true)
    _ = log.host(CCFrameAxes(), staged: true) { w in
        log.afterInitialLayout(in: w) {
            let b = CCWindowBox.all(w)
            for k in 0...6 {
                ccCompareWindow(log, "axis\(k)", b[k]?.rect, b[k+100]?.rect, dy: -244)
            }
            let s = b[0]?.scroll
            log.check(s?.adjustedContentInset.left == 12 && s?.adjustedContentInset.right == 12,
                      "control.insets", "12 12", "\(s?.adjustedContentInset ?? .zero)")
            log.done()
        }
    }
}
#endif
