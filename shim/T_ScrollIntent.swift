#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Drive the same callbacks that the hook issues at pan begin. A plain
// setContentOffset (the third list) deliberately does not use this path.
@MainActor func ccBeginScrollTest(_ view: UIView, _ s: UIScrollView) {
    if let p = view as? CCScrollProbeView, p.hook.scrollView === s {
        p.hook.onUserScroll.forEach { $0() }
    }
    for child in view.subviews { ccBeginScrollTest(child, s) }
}

// Replace the underlying scroll view without invalidating the background's
// constraints. Exercise the exact update path used by the representable.
@MainActor private func ccTestReplacement(_ parent: UIView, _ log: CCRoundLog) {
    let holder = UIView(frame: CGRect(x: 12, y: 68, width: 150, height: 110))
    parent.addSubview(holder)
    let original = UIScrollView(frame: holder.bounds)
    let hook = CCScrollHook()
    let probe = CCScrollProbeView(hook: hook)
    var phases: [CCScrollPhase] = []
    let config = CCScrollProbe { h in h.onPhase.append { _, next, _ in phases.append(next) } }
    holder.addSubview(original)
    probe.frame = holder.bounds
    holder.addSubview(probe)
    config.updateProbe(probe, animated: false)
    holder.layoutIfNeeded()
    log.check(hook.scrollView === original, "attach", "first scroll view", "attached=\(hook.scrollView === original)")
    hook.testBeginDrag()
    original.removeFromSuperview()
    let next = UIScrollView(frame: holder.bounds)
    holder.addSubview(next)
    config.updateProbe(probe, animated: false)
    probe.layoutIfNeeded()
    log.check(hook.scrollView === next, "replace", "second scroll view", "attached=\(hook.scrollView === next)")
    hook.detach()
    log.check(phases == [.interacting, .idle], "phase", "interacting and idle", "\(phases)")
    holder.removeFromSuperview()
}

private final class CCIntentModel: ObservableObject {
    @Published var selected: Int?
    @Published var preset: Int? = 12
    @Published var position = CCScrollPosition(idType: Int.self)
    @Published var edge = CCScrollPosition(idType: Int.self, edge: .bottom)
    @Published var growth: CGFloat = 0
    @Published var inset: CGFloat = 0
    var ids: [Int] = [], initial: [Int] = []
    var appearances = 0
}

private struct CCIntentScreen: View {
    @ObservedObject var m: CCIntentModel
    private var list: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(0..<32, id: \.self) { i in
                    Text("Item \(i)").frame(height: 40)
                }
            }.scrollTargetLayout()
        }
    }
    var body: some View {
        VStack(spacing: 8) {
            // iOS 16 expands the scroll view by the safe-area inset. Keep
            // its measured size fixed to isolate the obscured strip.
            list.frame(height: 156 - m.inset)
                .scrollPosition(id: Binding(get: { m.selected }, set: {
                    m.ids.append($0 ?? -1); m.selected = $0
                }), anchor: .bottom)
                .scrollPosition($m.position, anchor: .bottom)
                .contentMargins(.bottom, m.inset, for: CCContentMarginPlacement.scrollContent)
                .onAppear { m.appearances += 1 }
            list.frame(height: 144 - m.inset)
                .scrollPosition(id: Binding(get: { m.preset }, set: {
                    m.initial.append($0 ?? -1); m.preset = $0
                }), anchor: .center)
                .contentMargins(.top, m.inset, for: CCContentMarginPlacement.scrollContent)
            ScrollView { Color.blue.frame(height: 1120 + m.growth) }
                .frame(height: 132).scrollPosition($m.edge, anchor: nil)
            ScrollView { Color.gray.frame(height: 1120) }
                .frame(height: 120).defaultScrollAnchor(.bottom, for: CCScrollAnchorRole.initialOffset)
        }
    }
}
@MainActor @_cdecl("cc_selftest_scrollintent")
public func cc_selftest_scrollintent() {
    let log = CCRoundLog("scrollintent", afterHost: true), m = CCIntentModel()
    _ = log.host(CCIntentScreen(m: m), staged: true) { w in
        DispatchQueue.main.asyncAfter(deadline: .now()+0.85) {
            log.afterInitialLayout(in: w) { inspect(w) }
        }
        @MainActor func inspect(_ w: UIWindow) {
            var lists: [UIScrollView] = []
            @MainActor func collect(_ v: UIView) {
                if let s = v as? UIScrollView { lists.append(s); return }
                v.subviews.forEach { collect($0) }
            }
            collect(w)
            lists.sort { $0.convert($0.bounds, to: w).minY < $1.convert($1.bounds, to: w).minY }
            guard lists.count == 4, let root = w.rootViewController else {
                log.check(false,"views","four lists","\(lists.count)"); log.done(); return
            }
            let a = lists[0], b = lists[1], c = lists[2], d = lists[3]
            @MainActor func move(_ s: UIScrollView, _ y: CGFloat) {
                s.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            }
            let steps: [@MainActor () -> Void] = [
                {
                    log.trace("heights=\(lists.map { $0.bounds.height }) positions=\(lists.map { $0.contentOffset.y })")
                    log.check(m.selected == nil && m.position.viewID == nil && m.ids.isEmpty,
                              "quiet","no initial writes","ids=\(m.ids) position=\(String(describing:m.position.viewID))")
                    log.check(m.initial.isEmpty && m.preset == 12 && abs(b.contentOffset.y-428) < 3,
                              "preset","12 only, y=428","writes=\(m.initial) y=\(b.contentOffset.y)")
                    log.check(abs(c.contentOffset.y-988)<3 && abs(d.contentOffset.y-1000)<3,
                              "edges","988,1000","\(c.contentOffset.y),\(d.contentOffset.y)")
                    move(c, 248); move(d, 215)
                    m.inset = 36
                }, {
                    log.check(abs(a.bounds.height - 156) < 1 && abs(b.bounds.height - 144) < 1 &&
                              abs(a.adjustedContentInset.bottom - 36) < 1 && abs(b.adjustedContentInset.top - 36) < 1,
                              "insets","36,36","\(a.adjustedContentInset.bottom),\(b.adjustedContentInset.top)")
                    m.growth = 140
                    ccBeginScrollTest(w,a); ccBeginScrollTest(w,b)
                    move(a, 291); move(b, 282)
                }, {
                    log.trace("settled heights=\(lists.map { $0.bounds.height }) y=\(lists.map { $0.contentOffset.y })")
                    // (291 + 156 - 36) / 40 -> 10. (282 + 36 + 54) / 40 -> 9.
                    log.check(m.selected == 10 && m.position.viewID(type: Int.self) == 10,
                              "bottom","10","ids=\(m.ids) position=\(String(describing:m.position.viewID)) inset=\(a.adjustedContentInset.bottom)")
                    log.check(m.preset == 9,"center","9","writes=\(m.initial) inset=\(b.adjustedContentInset.top)")
                    log.check(c.contentSize.height > 1240 && abs(c.contentOffset.y-248)<3,
                              "external","248 after growth","y=\(c.contentOffset.y) h=\(c.contentSize.height)")
                    w.rootViewController = UIViewController()
                }, {
                    if let parent = w.rootViewController?.view { ccTestReplacement(parent, log) }
                    w.rootViewController = root
                }, {
                    log.check(m.appearances >= 2 && abs(a.contentOffset.y-291)<3 && abs(b.contentOffset.y-282)<3,
                              "return","291,282","appeared=\(m.appearances) y=\(a.contentOffset.y),\(b.contentOffset.y)")
                    log.check(abs(d.contentOffset.y-215)<3 && abs(c.contentOffset.y-248)<3,
                              "reattach","215,248","y=\(d.contentOffset.y),\(c.contentOffset.y)")
                    // Leave a real user sample queued when the application
                    // replaces the ID. It must not defeat the new command.
                    ccBeginScrollTest(w,a)
                    move(a,420)
                    m.ids = []
                    m.selected = 25
                }, {
                    log.check(m.selected == 25 && m.ids.isEmpty && a.contentOffset.y > 850,
                              "command","no stale write, row 25","id=\(m.selected ?? -1) writes=\(m.ids) y=\(a.contentOffset.y)")
                    log.done()
                }
            ]
            @MainActor func run(_ i: Int) {
                guard !w.isHidden else { return }
                steps[i]()
                if i+1 < steps.count {
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.54) { run(i+1) }
                }
            }
            run(0)
        }
    }
}
#endif
