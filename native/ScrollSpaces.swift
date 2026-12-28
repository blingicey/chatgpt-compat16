// Runs on an unmodified iOS 18 simulator and prints what SwiftUI itself answers for the scroll view's coordinate space
// and for scrollTransition. The compatibility layer is built from these numbers.
import SwiftUI
import UIKit

func say(_ s: String) { fputs("[native] \(s)\n", stderr) }
func f(_ v: CGFloat) -> String { String(format: "%.2f", v) }
func f(_ r: CGRect?) -> String { r.map { "(\(f($0.minX)),\(f($0.minY)),\(f($0.width)),\(f($0.height)))" } ?? "nil" }

@MainActor final class Store { static var notes: [String: String] = [:] }
struct Mark: UIViewRepresentable {
    let id: String
    func makeUIView(context: Context) -> UIView { let v = UIView(); v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: UIView, context: Context) { v.accessibilityIdentifier = id }
}
@MainActor func find(_ id: String, _ v: UIView) -> UIView? {
    if v.accessibilityIdentifier == id { return v }
    for s in v.subviews { if let r = find(id, s) { return r } }
    return nil
}
@MainActor func scrolls(_ v: UIView) -> [UIScrollView] { (v is UIScrollView ? [v as! UIScrollView] : []) + v.subviews.flatMap(scrolls) }

struct Reader: View {
    let id: String
    var body: some View {
        Color.orange.frame(width: 100, height: 40).background(Mark(id: id)).background(GeometryReader { p in
            let s = "global=\(f(p.frame(in: .global))) near=\(f(p.frame(in: .scrollView))) v=\(f(p.frame(in: .scrollView(axis: .vertical)))) h=\(f(p.frame(in: .scrollView(axis: .horizontal)))) bounds=\(f(p.bounds(of: .scrollView))) bv=\(f(p.bounds(of: .scrollView(axis: .vertical)))) bh=\(f(p.bounds(of: .scrollView(axis: .horizontal))))"
            let _ = MainActor.assumeIsolated { Store.notes[id] = s }
            Color.clear
        })
    }
}
struct Column<V: View>: View {
    @ViewBuilder let content: V
    var body: some View { VStack(alignment: .leading, spacing: 0) { Color.gray.frame(width: 60, height: 60); content; Color.gray.frame(width: 10, height: 2000) } }
}
struct Cases { let name: String; let view: AnyView; let id: String }
@MainActor func cases() -> [Cases] { [
    .init(name: "plain", view: AnyView(ScrollView { Column { Reader(id: "plain") } }), id: "plain"),
    .init(name: "nav", view: AnyView(NavigationStack { ScrollView { Column { Reader(id: "nav") } }.navigationTitle("T").navigationBarTitleDisplayMode(.inline) }), id: "nav"),
    .init(name: "navinset", view: AnyView(NavigationStack { ScrollView { Column { Reader(id: "navinset") } }.safeAreaInset(edge: .bottom, spacing: 0) { Color.red.frame(height: 80) }.navigationTitle("T").navigationBarTitleDisplayMode(.inline) }), id: "navinset"),
    .init(name: "margins", view: AnyView(NavigationStack { ScrollView { Column { Reader(id: "margins") } }.contentMargins(.top, 30, for: .scrollContent).contentMargins(.horizontal, 16, for: .scrollContent).navigationTitle("T").navigationBarTitleDisplayMode(.inline) }), id: "margins"),
    .init(name: "small", view: AnyView(ScrollView { Column { Reader(id: "small") } }.frame(width: 250, height: 300).offset(x: 20, y: 30)), id: "small"),
    .init(name: "nested", view: AnyView(NavigationStack { ScrollView { Column { ScrollView(.horizontal) { HStack(spacing: 0) { Color.blue.frame(width: 70, height: 20); Reader(id: "nested"); Color.blue.frame(width: 900, height: 20) } }.contentMargins(.horizontal, 24, for: .scrollContent) } }.navigationTitle("T").navigationBarTitleDisplayMode(.inline) }), id: "nested"),
    .init(name: "none", view: AnyView(VStack { Reader(id: "none") }), id: "none"),
    .init(name: "overlay", view: AnyView(ScrollView { Column { EmptyView() } }.overlay(alignment: .top) { Reader(id: "overlay") }), id: "overlay"),
    .init(name: "list", view: AnyView(NavigationStack { List { ForEach(0..<30, id: \.self) { i in if i == 2 { Reader(id: "list") } else { Text("\(i)") } } }.navigationTitle("T").navigationBarTitleDisplayMode(.inline) }), id: "list"),
    .init(name: "ignore", view: AnyView(ScrollView { Column { Reader(id: "ignore") } }.ignoresSafeArea()), id: "ignore"),
] }

struct Strip: View {
    let name: String, axis: Axis, config: ScrollTransitionConfiguration
    var item: CGFloat = 60
    var body: some View {
        ScrollView(axis == .horizontal ? .horizontal : .vertical) {
            let rows = ForEach(0..<16, id: \.self) { i in
                Color.green.frame(width: item, height: item).background(Mark(id: "\(name).base\(i)"))
                    .overlay(Color.black.frame(width: 10, height: 10).background(Mark(id: "\(name).fx\(i)"))
                        .frame(width: item, height: item)
                        .scrollTransition(config) { e, phase in axis == .horizontal ? e.offset(x: 0, y: phase.value * 100) : e.offset(x: phase.value * 100, y: 0) })
            }
            if axis == .horizontal { HStack(spacing: 10) { rows } } else { VStack(spacing: 10) { rows } }
        }
    }
}
struct Phases: View {   // which phases the closure is asked for, and how a scale is blended
    let config: ScrollTransitionConfiguration
    var body: some View {
        ScrollView(.horizontal) { HStack(spacing: 10) { ForEach(0..<16, id: \.self) { i in
            Color.green.frame(width: 60, height: 60).background(Mark(id: "ph.fx\(i)"))
                .scrollTransition(config) { e, phase in
                    MainActor.assumeIsolated { if i == 4 { Store.notes["phase \(phase)", default: ""] += "x" } }
                    return e.scaleEffect(x: 1 - 0.5 * abs(phase.value), y: 1 - 0.25 * phase.value).opacity(phase.isIdentity ? 1 : 0.2)
                }.background(Mark(id: "ph.base\(i)"))
        } } }
    }
}

@MainActor final class Runner {
    let window: UIWindow; var queue: [@MainActor (@escaping @MainActor () -> Void) -> Void] = []
    init(_ w: UIWindow) { window = w }
    func show(_ v: AnyView) { window.rootViewController = UIHostingController(rootView: v); window.makeKeyAndVisible() }
    func later(_ s: Double = 0.35, _ f: @escaping @MainActor () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s) { f() } }
    func start() {
        for c in cases() { queue.append { next in
            self.show(c.view)
            self.later(0.6) {
                let all = scrolls(self.window)
                @MainActor func note(_ step: String) {
                    let s = all.map { "off=(\(f($0.contentOffset.x)),\(f($0.contentOffset.y))) win=\(f($0.convert($0.bounds, to: nil))) adj=(\(f($0.adjustedContentInset.top)),\(f($0.adjustedContentInset.left)),\(f($0.adjustedContentInset.bottom)),\(f($0.adjustedContentInset.right))) size=(\(f($0.contentSize.width)),\(f($0.contentSize.height)))" }.joined(separator: " | ")
                    say("space \(c.name) \(step) \(Store.notes[c.id] ?? "-") UIKIT \(s)")
                }
                note("rest")
                for s in all { s.contentOffset.y += s.contentSize.height > s.bounds.height ? 200 : 0; if s.contentSize.width > s.bounds.width + 1 { s.contentOffset.x += 50 } }
                self.later { note("moved")
                    for s in all where s.contentSize.height > s.bounds.height { s.contentOffset.y = -s.adjustedContentInset.top - 60 }
                    self.later { note("over"); next() }
                }
            }
        } }
        let centered = ScrollTransitionConfiguration.interactive.threshold(.centered)
        let strips: [(String, Axis, ScrollTransitionConfiguration)] = [
            ("hplain", .horizontal, .interactive), ("hcentered", .horizontal, centered), ("heasein", .horizontal, .interactive(timingCurve: .easeIn)),
            ("hlinear", .horizontal, .interactive(timingCurve: .linear)), ("vnavplain", .vertical, .interactive), ("vnavcentered", .vertical, centered), ("hmargin", .horizontal, centered)]
        for (name, axis, config) in strips { queue.append { next in
            let strip = Strip(name: name, axis: axis, config: config)
            if axis == .vertical { self.show(AnyView(NavigationStack { strip.navigationTitle("T").navigationBarTitleDisplayMode(.inline) })) }
            else if name == "hmargin" { self.show(AnyView(strip.contentMargins(.horizontal, 40, for: .scrollContent).frame(width: 300, height: 260))) }
            else { self.show(AnyView(strip.frame(width: 300, height: 260))) }
            self.later(0.6) { self.sweep(name, axis, 0, next) }
        } }
        queue.append { next in
            self.show(AnyView(Phases(config: .interactive(timingCurve: .linear)).frame(width: 300)))
            self.later(0.6) { self.phases(0, next) }
        }
        step()
    }
    func sweep(_ name: String, _ axis: Axis, _ i: Int, _ next: @escaping @MainActor () -> Void) {
        guard i < 14, let s = scrolls(window).first else { next(); return }
        let start = axis == .horizontal ? -s.adjustedContentInset.left : -s.adjustedContentInset.top
        let o = start + (i == 13 ? -45 : CGFloat(i) * 23)
        s.contentOffset = axis == .horizontal ? CGPoint(x: o, y: s.contentOffset.y) : CGPoint(x: s.contentOffset.x, y: o)
        later(0.12) {
            let win = s.convert(s.bounds, to: nil), a = s.adjustedContentInset
            var out: [String] = []
            for k in 0..<16 {
                guard let b = find("\(name).base\(k)", self.window), let e = find("\(name).fx\(k)", self.window) else { continue }
                let br = b.convert(b.bounds, to: nil), er = e.convert(e.bounds, to: nil)
                let pos = axis == .horizontal ? br.minX - win.minX : br.minY - win.minY
                let fx = axis == .horizontal ? er.midY - br.midY : er.midX - br.midX
                out.append("\(f(pos)):\(f(fx))")
            }
            say("fx \(name) off=\(f(o)) view=\(f(axis == .horizontal ? win.width : win.height)) inset=\(f(axis == .horizontal ? a.left : a.top)),\(f(axis == .horizontal ? a.right : a.bottom)) \(out.joined(separator: " "))")
            self.sweep(name, axis, i + 1, next)
        }
    }
    func phases(_ i: Int, _ next: @escaping @MainActor () -> Void) {
        guard i < 6, let s = scrolls(window).first else { say("phases \(Store.notes.filter { $0.key.hasPrefix("phase") }.mapValues(\.count))"); next(); return }
        s.contentOffset.x = CGFloat(i) * 17
        later(0.12) {
            let win = s.convert(s.bounds, to: nil)
            let out = (0..<16).compactMap { k -> String? in
                guard let b = find("ph.base\(k)", self.window), let e = find("ph.fx\(k)", self.window) else { return nil }
                let br = b.convert(b.bounds, to: nil), er = e.convert(e.bounds, to: nil)
                var o: Float = 1; var v: UIView? = e; while let x = v { o *= x.layer.opacity; v = x.superview }
                return "\(f(br.minX - win.minX)):\(f(er.width))x\(f(er.height))@\(String(format: "%.3f", o))"
            }
            say("scale off=\(f(s.contentOffset.x)) \(out.joined(separator: " "))"); self.phases(i + 1, next)
        }
    }
    func step() {
        guard !queue.isEmpty else { say("ALL DONE"); return }
        let q = queue.removeFirst(); q { self.later(0.05) { self.step() } }
    }
}
@main final class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?; var runner: Runner?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds); window = w
        say("system \(UIDevice.current.systemVersion) screen \(f(w.bounds))")
        let r = Runner(w); runner = r; r.start(); return true
    }
}
