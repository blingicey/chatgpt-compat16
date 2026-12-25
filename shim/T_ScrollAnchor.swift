#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// The touch flags are controllable. The actual list, offsets, window
// transitions, KVO and default anchor modifier all run through UIKit.
private final class CCTouchList: UIScrollView {
    var touching = false
    var moving = false
    override var isTracking: Bool { touching }
    override var isDragging: Bool { moving }
}

private struct CCTouchSurface: UIViewRepresentable {
    let list: CCTouchList
    func makeUIView(context: Context) -> CCTouchList {
        list.contentInsetAdjustmentBehavior = .never
        list.contentSize = CGSize(width: 100, height: 800)
        return list
    }
    func updateUIView(_ view: CCTouchList, context: Context) {}
}

@MainActor @_cdecl("cc_selftest_scrollanchor")
public func cc_selftest_scrollanchor() {
    let log = CCRoundLog("scrollanchor", afterHost: true)
    let rest = CCTouchList(), moved = CCTouchList(), away = CCTouchList(), initial = CCTouchList()
    let lists = [rest, moved, away, initial]
    let screen = VStack(spacing: 12) {
        CCTouchSurface(list: rest).frame(height: 100).defaultScrollAnchor(.bottom)
        CCTouchSurface(list: moved).frame(height: 100).defaultScrollAnchor(.bottom)
        CCTouchSurface(list: away).frame(height: 100).defaultScrollAnchor(.bottom)
        CCTouchSurface(list: initial).frame(height: 100)
            .defaultScrollAnchor(.bottom, for: CCScrollAnchorRole.initialOffset)
    }
    _ = log.host(screen, staged: true) { window in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard let root = window.rootViewController else { return }
            @MainActor func check(_ name: String, _ list: CCTouchList, _ y: CGFloat) {
                log.check(list.window === window && abs(list.contentOffset.y - y) < 1, name,
                          "y=\(y)", "y=\(list.contentOffset.y) height=\(list.contentSize.height)")
            }
            let steps: [@MainActor () -> Void] = [
                {
                    log.check(lists.allSatisfy { abs($0.contentOffset.y - 700) < 1 },
                              "initial", "700 on all lists", "\(lists.map { $0.contentOffset.y })")
                    rest.touching = true
                    moved.touching = true
                    rest.contentSize.height += 80
                    moved.contentSize.height += 80
                }, {
                    check("resting", rest, 700)
                    moved.moving = true
                    moved.contentOffset.y = 255
                    rest.contentSize.height += 40
                }, {
                    check("drag", moved, 255)
                    rest.touching = false
                    moved.touching = false
                    moved.moving = false
                    // A resting touch can end without another KVO notification.
                }, {
                    check("release", rest, 820)
                    rest.contentSize.height += 60
                    moved.contentSize.height += 60
                }, {
                    check("follow", rest, 880)
                    check("unpin", moved, 255)
                    // Re-establish the same starting offset on the old build
                    // so the off-window case is independent of the touch case.
                    rest.contentOffset.y = 880
                }, {
                    window.rootViewController = UIViewController()
                }, {
                    log.check(lists.allSatisfy { $0.window == nil }, "away", "off window", "\(rest.window == nil)")
                    for list in lists { list.contentSize.height += 120 }
                    away.contentOffset.y = 222
                    window.rootViewController = root
                }, {
                    check("returnPinned", rest, 1000)
                    check("returnMoved", moved, 255)
                    check("returnChanged", away, 222)
                    check("initialOnly", initial, 700)
                    rest.contentOffset.y = 240
                }, {
                    rest.contentSize.height += 30
                }, {
                    check("once", rest, 240)
                    log.done()
                }
            ]
            @MainActor func run(_ index: Int) {
                guard !window.isHidden else { return }
                steps[index]()
                if index + 1 < steps.count {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { run(index + 1) }
                }
            }
            log.afterInitialLayout(in: window) { run(0) }
        }
    }
}
#endif
