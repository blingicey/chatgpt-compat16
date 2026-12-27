#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// A stateful grid and an independently bouncing horizontal shelf inside
// the same scroll view. The cell's identity must survive a policy change.
private final class CCBounceModel: ObservableObject {
    @Published var policy = CCScrollBounceBehavior.always
    @Published var grid = true
    var ids = Set<UUID>()
}
private struct CCBounceGrid: View {
    let model: CCBounceModel
    @State private var id = UUID()
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
            ForEach(0..<4, id: \.self) { _ in
                Color.teal.frame(height: 40)
            }
        }.onAppear { model.ids.insert(id) }
    }
}
private struct CCBounceRoot: View {
    @ObservedObject var model: CCBounceModel
    var body: some View {
        ScrollView {
            ScrollView(.horizontal) {
                LazyHStack { Text("Shelf").frame(width: 84) }
            }.frame(height: 48)
                .g16_scrollBounceBehavior(.always, axes: .horizontal)
            if model.grid { CCBounceGrid(model: model) }
        }.frame(width: 240, height: 320)
            .g16_scrollBounceBehavior(model.policy, axes: .vertical)
    }
}

@MainActor @_cdecl("cc_selftest_bounce16")
public func cc_selftest_bounce16() {
    // 3.25 s of steps. Runner stalls on the 16.1 and 16.4 simulators took
    // 9.3 to 28 s (jf029, jf030, jf036, jf038) with every check passing.
    let log = CCRoundLog("bounce16", afterHost: true, timeout: 40)
    // A new view may attach before the former probe's detach. Replay the
    // callbacks in that order, then in the weak-owner-already-gone case.
    let box = CCLegacyBounce.Box()
    let first = UIScrollView(), second = UIScrollView()
    first.alwaysBounceVertical = false
    second.alwaysBounceVertical = true
    box.apply(first, always: true, axes: .vertical)
    box.apply(second, always: false, axes: .vertical)
    box.restore(first)
    box.restore(second)
    log.check(!first.alwaysBounceVertical && second.alwaysBounceVertical, "lateDetach",
              "each owner restored", "first=\(first.alwaysBounceVertical) second=\(second.alwaysBounceVertical)")
    autoreleasepool {
        let former = UIScrollView()
        former.alwaysBounceHorizontal = true
        box.apply(former, always: false, axes: .horizontal)
    }
    second.alwaysBounceHorizontal = false
    box.apply(second, always: true, axes: .horizontal)
    box.restore(second)
    log.check(!second.alwaysBounceHorizontal, "reuse", "fresh snapshot", "horizontal=\(second.alwaysBounceHorizontal)")

    let model = CCBounceModel()
    _ = log.host(CCBounceRoot(model: model), staged: true) { w in
        @MainActor func check(_ step: String, always: Bool?) {
            w.layoutIfNeeded()
            guard let outer = CCRoundLog.find(UIScrollView.self, in: w),
                  let inner = outer.subviews.compactMap({ CCRoundLog.find(UIScrollView.self, in: $0) }).first else {
                log.check(false, step, "two scroll views", "not mounted")
                return
            }
            let x = inner.bounces && inner.alwaysBounceHorizontal
            let y = outer.bounces && outer.alwaysBounceVertical
            log.check(x && (always == nil || y == always), step, "independent axes",
                      "horizontal=\(x) vertical=\(y) nested=\(inner.isDescendant(of: outer))")
        }
        ccReadSteps([
            (0.75, {
                check("always", always: true)
                log.check(model.ids.count == 1, "mounted", "one grid", "ids=\(model.ids.count)")
                model.policy = .basedOnSize
            }),
            (0.5, {
                check("short", always: false)
                model.policy = .automatic
            }),
            (0.5, {
                check("automatic", always: nil)
                model.policy = .always
            }),
            (0.5, {
                check("back", always: true)
                log.check(model.ids.count == 1, "continuity", "one grid across policies", "ids=\(model.ids.count)")
                model.grid = false
            }),
            (0.5, {
                check("removed", always: true)
                model.grid = true
            }),
            (0.5, {
                check("reinsert", always: true)
                log.check(model.ids.count == 2, "fresh", "one intentional replacement", "ids=\(model.ids.count)")
                log.done()
            })
        ])
    }
}
#endif
