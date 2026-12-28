#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Like ValdiScrollViewportView: paging is applied to a view that has the ScrollView inside.
private struct CCPagerBox<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { VStack(spacing: 0) { ScrollView(.horizontal) { content() } } }
}

private struct CCProductPages: View {
    @State private var selected: Int?
    private func photo(_ i: Int) -> some View {
        Color.orange.frame(height: 54).background(CCWindowMark(i))
    }
    var body: some View {
        VStack(spacing: 12) {
            // CGF b78d68..b790d0, b7988c..b79a7c. The position listener
            // makes scrollTargetLayout rebuild the lazy row in the shim.
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<24, id: \.self) { i in
                        photo(i).containerRelativeFrame(.horizontal)
                    }
                }.scrollTargetLayout()
            }
            .scrollTargetBehavior(CCPagingScrollTargetBehavior())
            .scrollPosition(id: $selected)
            .scrollIndicators(.hidden)
            .g16_scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onScrollPhaseChange { (_: CCScrollPhase, _: CCScrollPhase) in }
            .frame(width: 240, height: 64, alignment: .top)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<24, id: \.self) { i in
                        photo(100+i).frame(width: 240)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(width: 240, height: 64, alignment: .top)
            CCPagerBox {
                LazyHStack(spacing: 0) {
                    ForEach(0..<24, id: \.self) { i in
                        photo(200+i).containerRelativeFrame(.horizontal)
                    }
                }
            }
            .scrollTargetBehavior(CCPagingScrollTargetBehavior())
            .scrollIndicators(.hidden)
            .frame(width: 240, height: 64, alignment: .top)
        }
    }
}

@MainActor @_cdecl("cc_selftest_layoutpager")
public func cc_selftest_layoutpager() {
    let log = CCRoundLog("layoutpager", afterHost: true, timeout: 25)
    _ = log.host(CCProductPages(), staged: true) { w in
        @MainActor func inspect(_ page: Int) -> [UIScrollView] {
            let b = CCWindowBox.all(w)
            let actual = b[page], control = b[page+100]
            ccCompareWindow(log, "page.\(page)", actual?.rect, control?.rect, dy: -76)
            log.check(actual?.first != nil && actual?.first == control?.first,
                      "first.\(page)", "\(String(describing:control?.first))",
                      "\(String(describing:actual?.first))")
            let x = actual?.scroll?.contentOffset.x ?? -1
            log.check(abs(x-CGFloat(page*240)) < 0.51, "position.\(page)", "\(page*240)", "\(x)")
            let boxed = b[page+200]
            ccCompareWindow(log, "boxed.\(page)", boxed?.rect, control?.rect, dy: 76)
            log.check(boxed?.first != nil && boxed?.first == control?.first,
                      "boxed.first.\(page)", "\(String(describing:control?.first))", "\(String(describing:boxed?.first))")
            log.trace("keys=\(b.keys.sorted())")
            return [actual?.scroll,control?.scroll,boxed?.scroll].compactMap { $0 }
        }
        log.afterInitialLayout(in: w) {
            let ports = inspect(0)
            for port in ports { port.setContentOffset(CGPoint(x: 1440, y: 0), animated: false) }
            log.afterInitialLayout(in: w) {
                let moved = inspect(6)
                for port in moved { port.setContentOffset(.zero, animated: false) }
                log.afterInitialLayout(in: w) {
                    let back = inspect(0)
                    let same = ports.count == 3 && back.count == 3 && zip(ports, back).allSatisfy { $0 === $1 }
                    log.check(same, "identity", "the same three scroll views", "\(same) \(ports.count) \(back.count)")
                    log.done()
                }
            }
        }
    }
}
#endif
