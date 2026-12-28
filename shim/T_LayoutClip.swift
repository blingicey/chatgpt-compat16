#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCClipInputs: ObservableObject {
    @Published var disabled = true
    @Published var extra = true
}

private struct CCClipRows: View {
    @ObservedObject var inputs: CCClipInputs
    private func row(_ k: Int) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            let cards = HStack(spacing: 0) {
                Color.blue.frame(width: 130, height: 32)
                    .background(CCWindowMark(k)).offset(x: -24)
                Color.gray.frame(width: 420, height: 32)
            }
            if k == 1 { cards.scrollTargetLayout() } else { cards }
        }
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                row(1).scrollClipDisabled(inputs.disabled)
                    .scrollClipDisabled(inputs.extra)
                    .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())
                    .fixedSize(horizontal: false, vertical: true)
                row(2).fixedSize(horizontal: false, vertical: true)
                row(3).fixedSize(horizontal: false, vertical: true)
            }.frame(width: 220).frame(width: 320)
                .background(CCWindowMark(4))
        }.frame(width: 320, height: 220)
    }
}

@MainActor @_cdecl("cc_selftest_layoutclip")
public func cc_selftest_layoutclip() {
    let log = CCRoundLog("layoutclip", afterHost: true), inputs = CCClipInputs()
    _ = log.host(CCClipRows(inputs: inputs), staged: true) { w in
        log.afterInitialLayout(in: w) {
            let first = CCWindowBox.all(w)
            guard let scroll = first[1]?.scroll, let control = first[2]?.scroll,
                  let sibling = first[3]?.scroll, let outer = first[4]?.scroll else {
                log.check(false, "mount", "four scroll views", "\(first.count)")
                log.done()
                return
            }
            @MainActor func check(_ stage: String) {
                let boxes = CCWindowBox.all(w)
                control.clipsToBounds = !inputs.disabled && !inputs.extra
                ccCompareWindow(log, "\(stage).card", boxes[1]?.rect, boxes[2]?.rect, dy: -60)
                ccCompareWindow(log, "\(stage).viewport", scroll.convert(scroll.bounds, to: w),
                                control.convert(control.bounds, to: w), dy: -60)
                if stage == "overflow", let reference = boxes[2] {
                    var v: UIView? = reference
                    while let current = v {
                        if current.clipsToBounds || current is UIScrollView {
                            let r = current.convert(current.bounds, to: w)
                            log.trace("control viewport=\(current is UIScrollView) clip=\(current.clipsToBounds) \(r)")
                        }
                        v = current.superview
                    }
                    log.check(abs(reference.visible.width-130) < 0.51, "control.overflow", "130", "\(reference.visible)")
                }
                ccCompareWindow(log, "\(stage).visible", boxes[1]?.visible, boxes[2]?.visible, dy: -60)
                log.check(scroll.clipsToBounds == control.clipsToBounds, "\(stage).clip",
                          "\(control.clipsToBounds)", "\(scroll.clipsToBounds)")
                log.check(sibling.clipsToBounds && outer.clipsToBounds, "\(stage).scope",
                          "untouched", "\(sibling.clipsToBounds) \(outer.clipsToBounds)")
                log.check(boxes[1] === first[1] && boxes[1]?.scroll === scroll &&
                          scroll.contentOffset == control.contentOffset, "\(stage).stable",
                          "\(control.contentOffset)", "\(scroll.contentOffset)")
            }
            check("overflow")
            scroll.contentOffset.x = 12
            control.contentOffset.x = 12
            inputs.disabled = false
            log.afterInitialLayout(in: w) {
                check("oneOwner")
                inputs.extra = false
                log.afterInitialLayout(in: w) {
                    check("restore")
                    inputs.disabled = true
                    log.afterInitialLayout(in: w) {
                        check("repeat")
                        log.done()
                    }
                }
            }
        }
    }
}
#endif
