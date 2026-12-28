#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Check whether iOS 16 supplies the viewport *during* size negotiation.
private struct CCTrialWidth: ViewModifier {
    var width: CGFloat?
    func body(content: Content) -> some View { content.frame(width: width) }
}
@MainActor @_cdecl("cc_selftest_layoutprobe")
public func cc_selftest_layoutprobe() {
    let log = CCRoundLog("layoutprobe", afterHost: true)
    let trial = ScrollView(.horizontal) {
        LazyHStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { index in
                Color.red.frame(height: 24).background(CCWindowMark(index))
                    .modifier(_ScrollViewBoundsModifier { bounds in
                        CCTrialWidth(width: bounds?.width)
                    })
            }
        }
    }.frame(width: 254, height: 48)
    _ = log.host(trial, staged: true) { window in
        log.afterInitialLayout(in: window) {
            let mark = CCWindowBox.all(window)[0]
            log.check(mark?.first?.width == 254 && mark?.rect.width == 254, "bounds",
                      "254", "\(mark?.first?.width ?? -1) \(mark?.rect.width ?? -1)")
            log.done()
        }
    }
}
#endif
