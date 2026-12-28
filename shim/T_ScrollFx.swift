#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// The scroll view's own space inside visualEffect, and scrollTransition. The expected numbers are what an unmodified
// iOS 18 prints for the same views (native/ScrollSpaces.swift on branch wip/native-scroll).
private final class CCSpaceNotes: @unchecked Sendable { var last: [Int: [CGRect?]] = [:]; var calls = 0 }
private struct CCSpaceCell: View {
    let key: Int, notes: CCSpaceNotes
    var body: some View {
        Color.orange.frame(width: 100, height: 40).background(CCRectBox(key: key)).visualEffect { e, p in
            typealias N = CCNamedCoordinateSpace
            let spaces: [N] = [.scrollView, .scrollView(axis: .vertical), .scrollView(axis: .horizontal)]
            notes.calls += 1
            notes.last[key] = [p.frame(in: CoordinateSpace.global)] + spaces.map { p.frame(in: $0) } + spaces.map { p.bounds(of: $0) }
            return e.opacity(1)
        }
    }
}
private struct CCRectBox: UIViewRepresentable {
    let key: Int
    func makeUIView(context: Context) -> CCWindowBox { let v = CCWindowBox(); v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: CCWindowBox, context: Context) { v.tag = key }
}
private struct CCSpaceColumn<V: View>: View {
    @ViewBuilder let content: V
    var body: some View { VStack(alignment: .leading, spacing: 0) { Color.gray.frame(width: 60, height: 60); content; Color.gray.frame(width: 10, height: 2000) } }
}
@MainActor private func ccSpaceCase(_ i: Int, _ n: CCSpaceNotes) -> (String, AnyView)? {
    let cell = CCSpaceCell(key: 1, notes: n)
    switch i {
    case 0: return ("plain", AnyView(ScrollView { CCSpaceColumn { cell } }))
    case 1: return ("nav", AnyView(NavigationStack { ScrollView { CCSpaceColumn { cell } }.navigationTitle("T").navigationBarTitleDisplayMode(.inline) }))
    case 2: return ("inset", AnyView(NavigationStack { ScrollView { CCSpaceColumn { cell } }.safeAreaInset(edge: .bottom, spacing: 0) { Color.red.frame(height: 80) }.navigationTitle("T").navigationBarTitleDisplayMode(.inline) }))
    case 3: return ("margins", AnyView(NavigationStack { ScrollView { CCSpaceColumn { cell } }.contentMargins(.top, 30, for: CCContentMarginPlacement.scrollContent)
        .contentMargins(.horizontal, 16, for: CCContentMarginPlacement.scrollContent).navigationTitle("T").navigationBarTitleDisplayMode(.inline) }))
    case 4: return ("small", AnyView(ScrollView { CCSpaceColumn { cell } }.frame(width: 250, height: 300).offset(x: 20, y: 30)))
    case 5: return ("nested", AnyView(NavigationStack { ScrollView { CCSpaceColumn { ScrollView(.horizontal) { HStack(spacing: 0) {
        Color.blue.frame(width: 70, height: 20); cell; Color.blue.frame(width: 900, height: 20) } }.contentMargins(.horizontal, 24, for: CCContentMarginPlacement.scrollContent) } }
        .navigationTitle("T").navigationBarTitleDisplayMode(.inline) }))
    case 6: return ("none", AnyView(VStack { cell }))
    case 7: return ("overlay", AnyView(ScrollView { CCSpaceColumn { EmptyView() } }.overlay(alignment: .top) { cell }))
    case 8: return ("list", AnyView(NavigationStack { List { ForEach(0..<30, id: \.self) { i in if i == 2 { cell } else { Text("\(i)") } } }.navigationTitle("T").navigationBarTitleDisplayMode(.inline) }))
    default: return nil
    }
}
@MainActor private func ccScrolls(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(ccScrolls) }

@MainActor @_cdecl("cc_selftest_scrollspace")
public func cc_selftest_scrollspace() {
    let log = CCRoundLog("scrollspace", afterHost: true, timeout: 45), notes = CCSpaceNotes()
    guard let w = log.host(EmptyView(), staged: true, ready: { _ in }) else { return }
    @MainActor func near(_ a: CGRect?, _ b: CGRect?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a.minX - b.minX) < 0.51 && abs(a.minY - b.minY) < 0.51 && abs(a.width - b.width) < 0.51 && abs(a.height - b.height) < 0.51
    }
    @MainActor func run(_ i: Int) {
        guard let (name, view) = ccSpaceCase(i, notes) else { log.done(); return }
        notes.last = [:]
        w.rootViewController = UIHostingController(rootView: view)
        log.afterInitialLayout(in: w) {
            let all = ccScrolls(w), outer = all.first, inner = all.count > 1 ? all.last : nil
            log.check(i == 6 || i == 8 || all.count == (i == 5 ? 2 : 1), "\(name).scrolls", "the scroll views", "\(all.count)")
            @MainActor func look(_ step: String, y: CGFloat, x: CGFloat) {
                guard let got = notes.last[1], let global = got[0] else { log.check(false, "\(name).\(step)", "values", "none"); return }
                let box = CCWindowBox.all(w)[1]?.rect
                log.check(near(global, box), "\(name).\(step).global", "\(box ?? .null)", "\(global)")
                let size = CGSize(width: 100, height: 40)
                var want: [CGRect?] = [global, global, global, nil, nil, nil]
                if (i < 6), let o = outer {
                    let port = o.convert(o.bounds, to: nil).inset(by: o.adjustedContentInset).size
                    let left = i == 5 ? global.minX : 0                 // iOS 18: the outer space keeps the inner row's x
                    let v = CGRect(origin: CGPoint(x: left, y: y), size: size)
                    want = [v, v, global, CGRect(x: -left, y: -y, width: port.width, height: port.height), CGRect(x: -left, y: -y, width: port.width, height: port.height), nil]
                    if let n = inner, i == 5 {
                        let h = CGRect(origin: CGPoint(x: x, y: 0), size: size), s = n.convert(n.bounds, to: nil).inset(by: n.adjustedContentInset).size
                        want[0] = h; want[2] = h
                        want[3] = CGRect(x: -x, y: 0, width: s.width, height: s.height); want[5] = want[3]
                    }
                }
                for (k, id) in ["near", "v", "h", "bounds", "bv", "bh"].enumerated() {
                    log.check(near(got[k + 1], want[k]), "\(name).\(step).\(id)", want[k].map { "\($0)" } ?? "nil", got[k + 1].map { "\($0)" } ?? "nil")
                }
            }
            look("rest", y: 60, x: 70)
            for s in ccScrolls(w) {
                if s.contentSize.height > s.bounds.height + 1 { s.contentOffset.y += 200 }
                if s.contentSize.width > s.bounds.width + 1 { s.contentOffset.x += 50 }
            }
            log.afterInitialLayout(in: w) {
                look("moved", y: -140, x: 20)
                run(i + 1)
            }
        }
    }
    log.afterInitialLayout(in: w) { run(0) }
}

private struct CCStripScreen: View {
    let config: CCScrollTransitionConfiguration, margin: CGFloat, count: CCStripCount
    var squares = 16
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(0..<squares, id: \.self) { i in
                    Color.green.frame(width: 60, height: 60).background(CCRectBox(key: 100 + i))
                        .overlay(Color.black.frame(width: 10, height: 10).background(CCRectBox(key: 200 + i)).onAppear { count.appeared[i, default: 0] += 1 }
                            .frame(width: 60, height: 60)
                            .scrollTransition(config) { e, phase in e.offset(x: 0, y: phase.value * 100) })
                }
            }
        }
        .contentMargins(.horizontal, margin, for: CCContentMarginPlacement.scrollContent)
        .g16_scrollBounceBehavior(squares < 16 ? .basedOnSize : .automatic, axes: .horizontal)
        .frame(width: 300, height: 260)
    }
}
private final class CCStripCount { var appeared: [Int: Int] = [:] }

@MainActor @_cdecl("cc_selftest_scrolltransition")
public func cc_selftest_scrolltransition() {
    let log = CCRoundLog("scrolltransition", afterHost: true, timeout: 45)
    let centered = CCScrollTransitionConfiguration.interactive.threshold(.centered)
    // offset from the start, then the shift of the first six squares on iOS 18
    let cases: [(String, CCScrollTransitionConfiguration, CGFloat, [(CGFloat, [CGFloat])])] = [
        ("centered", centered, 0, [(0, [-76.82, -16.02, 2.45, 50.00, 97.55, 100]), (23, [-91.36, -34.08, -0.05, 28.85, 88.23, 100]), (46, [-98.82, -55.73, -4.18, 12.33, 71.99, 100])]),
        ("margin", centered, 40, [(0, [-62.16, -0.99, 37.84, 99.01, 100, 100]), (46, [-98.03, -33.19, 1.97, 66.81, 100, 100])]),
        ("linear", .interactive(timingCurve: .linear), 0, [(0, [0, 0, 0, 0, 66.67, 100]), (23, [-38.33, 0, 0, 0, 28.33, 100]), (46, [-76.67, 0, 0, 0, 0, 100])]),
        ("easein", .interactive(timingCurve: .easeIn), 0, [(0, [0.00, 0.00, 0.00, 0.00, 84.38, 100.00]), (23, [-55.07, 0.00, 0.00, 0.00, 42.31, 100.00]), (46, [-91.75, 0.00, 0.00, 0.00, 0.00, 100.00])]),
        // Three squares: all of it fits, and it does not bounce.
        ("short", centered, 0, [(0, [-76.82, -16.02, 2.45])]),
        ("plain", .interactive, 0, [(0, [0.00, 0.00, 0.00, 0.00, 76.82, 100.00]), (23, [-30.56, 0.00, 0.00, 0.00, 16.68, 100.00]), (46, [-88.79, 0.00, 0.00, 0.00, 0.00, 100.00])]),
    ]
    guard let w = log.host(EmptyView(), staged: true, ready: { _ in }) else { return }
    @MainActor func shifts() -> [CGFloat] {
        let b = CCWindowBox.all(w)
        return (0..<6).filter { b[100 + $0] != nil }.map { i in guard let a = b[100 + i]?.rect, let e = b[200 + i]?.rect else { return .nan }; return e.midY - a.midY }
    }
    @MainActor func text(_ v: [CGFloat]) -> String { v.map { String(format: "%.2f", $0) }.joined(separator: " ") }
    @MainActor func run(_ i: Int) {
        guard i < cases.count else { log.done(); return }
        let (name, config, margin, steps) = cases[i], count = CCStripCount()
        w.rootViewController = UIHostingController(rootView: CCStripScreen(config: config, margin: margin, count: count, squares: name == "short" ? 3 : 16))
        // What the first commit that shows the squares puts on screen.
        ccAfterCommit(w, when: { !(CCWindowBox.all(w)[200]?.bounds.isEmpty ?? true) }) {
            let v = shifts()
            log.check(v.count == steps[0].1.count && zip(v, steps[0].1).allSatisfy { abs($0 - $1) < 0.6 }, "\(name).first", text(steps[0].1), text(v))
            @MainActor func step(_ k: Int) {
                guard k < steps.count else {
                    log.check((0..<steps[0].1.count).allSatisfy { count.appeared[$0] == 1 }, "\(name).once", "1 each", "\(count.appeared.filter { $0.key < 6 })")
                    run(i + 1); return
                }
                guard let s = ccScrolls(w).first else { log.check(false, "\(name).scroll", "a scroll view", "none"); run(i + 1); return }
                s.contentOffset.x = -s.adjustedContentInset.left + steps[k].0
                ccAfterCommit(w, when: { true }) {
                    let v = shifts()
                    log.check(v.count == steps[k].1.count && zip(v, steps[k].1).allSatisfy { abs($0 - $1) < 0.6 }, "\(name).\(Int(steps[k].0))", text(steps[k].1), text(v))
                    step(k + 1)
                }
            }
            log.afterInitialLayout(in: w) { step(0) }
        }
    }
    log.afterInitialLayout(in: w) { run(0) }
}

/// Calls back right after the next commit in which `ready` holds: before the screen changes again.
@MainActor private func ccAfterCommit(_ w: UIWindow, when ready: @escaping @MainActor () -> Bool, _ action: @escaping @MainActor () -> Void) {
    let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.beforeWaiting, .exit]).rawValue, true, 2_000_001) { o, _ in
        MainActor.assumeIsolated {
            guard ready() else { return }
            CFRunLoopObserverInvalidate(o)
            action()
        }
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
    DispatchQueue.main.async {}
}

// A header that holds its place by the scroll view's space (image pages, Codex threads), on every commit.
private struct CCStickyScreen: View {
    let count: CCFxOnce
    @ObservedObject var later: CCFxLater
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    Color.orange.frame(width: 120, height: 40).background(CCRectBox(key: 5)).onAppear { count.appeared += 1 }
                        .visualEffect { e, p in e.offset(y: 20 - p.frame(in: CCNamedCoordinateSpace.scrollView(axis: .vertical)).minY) }
                    Color.green.frame(width: 120, height: 40).background(CCRectBox(key: 6))
                    // Asks for the scroll view's space only after a while, without any change of its own geometry.
                    Color.blue.frame(width: 120, height: 40).background(CCRectBox(key: 7))
                        .visualEffect { [on = later.on] e, p in e.offset(x: on ? p.frame(in: CCNamedCoordinateSpace.scrollView).minY / 10 : 0) }
                    Color.gray.frame(width: 10, height: 2400)
                }
            }.navigationTitle("T").navigationBarTitleDisplayMode(.inline)
        }
    }
}
private final class CCFxOnce { var appeared = 0 }
private final class CCFxLater: ObservableObject { @Published var on = false }
@MainActor @_cdecl("cc_selftest_scrollsticky")
public func cc_selftest_scrollsticky() {
    let log = CCRoundLog("scrollsticky", afterHost: true, timeout: 25), count = CCFxOnce(), later = CCFxLater()
    guard let w = log.host(EmptyView(), staged: true, ready: { _ in }) else { return }
    log.afterInitialLayout(in: w) {
        w.rootViewController = UIHostingController(rootView: CCStickyScreen(count: count, later: later))
        @MainActor func top() -> CGFloat { ccScrolls(w).first.map { $0.convert($0.bounds, to: nil).inset(by: $0.adjustedContentInset).minY } ?? -1 }
        @MainActor func scroll() {
            guard let s = ccScrolls(w).first else { log.check(false, "scroll", "a scroll view", "none"); log.done(); return }
            var rows: [(CGFloat, CGFloat)] = []
            let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.beforeWaiting, .exit]).rawValue, true, 2_000_001) { _, _ in
                MainActor.assumeIsolated {
                    let b = CCWindowBox.all(w)
                    if let a = b[5]?.rect.minY, let m = b[6]?.rect.minY, rows.last.map({ $0 != (a, m) }) ?? true { rows.append((a, m)) }
                }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
            s.setContentOffset(CGPoint(x: 0, y: 500), animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                CFRunLoopObserverInvalidate(o)
                let want = top() + 20, off = rows.map { abs($0.0 - want) }.max() ?? 99
                log.check(Set(rows.map(\.1)).count > 5, "moving", "more than 5 positions", "\(Set(rows.map(\.1)).count)")
                log.check(off < 1, "holds", "\(want) on every commit", "worst \(off)")
                log.check(count.appeared == 1, "once", "1", "\(count.appeared)")
                log.done()
            }
        }
        ccAfterCommit(w, when: { !(CCWindowBox.all(w)[5]?.bounds.isEmpty ?? true) }) {
            let y = CCWindowBox.all(w)[5]?.rect.minY ?? -1
            log.check(abs(y - top() - 20) < 0.6, "first", "\(top() + 20)", "\(y)")
            log.afterInitialLayout(in: w) {
                @MainActor func shift() -> CGFloat { let b = CCWindowBox.all(w); return (b[7]?.rect.midX ?? -99) - (b[6]?.rect.midX ?? 0) }
                log.check(abs(shift()) < 0.6, "later.before", "0", "\(shift())")
                var seen: [CGFloat] = []
                let o = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.beforeWaiting, .exit]).rawValue, true, 2_000_001) { _, _ in
                    MainActor.assumeIsolated { seen.append(shift()) }
                }
                CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes)
                later.on = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    CFRunLoopObserverInvalidate(o)
                    // It goes straight from where it was to its place; nothing else is ever on screen.
                    let late = seen.firstIndex { abs($0 - 10) < 0.6 } ?? -1
                    log.check(abs(shift() - 10) < 0.6, "later.after", "10", "\(shift())")
                    log.check(late >= 0 && late < 4 && seen.prefix(late).allSatisfy { abs($0) < 0.6 } && seen.dropFirst(late).allSatisfy { abs($0 - 10) < 0.6 },
                              "later.frames", "0 for less than four commits, then 10", "\(seen.prefix(8))")
                    scroll()
                }
            }
        }
    }
}
#endif
