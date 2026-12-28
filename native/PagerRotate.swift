// Runs on an unmodified iOS 18 simulator and prints where a pager stands after its width changes (turning the phone).
import SwiftUI
import UIKit

func say(_ s: String) { fputs("[native] \(s)\n", stderr) }
func f(_ v: CGFloat) -> String { String(format: "%.2f", v) }
@MainActor func scrolls(_ v: UIView) -> [UIScrollView] { (v is UIScrollView ? [v as! UIScrollView] : []) + v.subviews.flatMap(scrolls) }

final class Model: ObservableObject { @Published var id: Int?; init(_ i: Int?) { id = i } }
struct Pager: View {
    let lazy: Bool, target: Bool, position: Bool, behavior: Int, spacing: CGFloat, margin: CGFloat
    @ObservedObject var model: Model
    @ViewBuilder var row: some View {
        let pages = ForEach(0..<12, id: \.self) { i in Color(hue: Double(i) / 12, saturation: 1, brightness: 1).frame(height: 80).containerRelativeFrame(.horizontal) }
        if lazy { LazyHStack(spacing: spacing) { pages } } else { HStack(spacing: spacing) { pages } }
    }
    @ViewBuilder var scroll: some View {
        let s = ScrollView(.horizontal) { if target { row.scrollTargetLayout() } else { row } }.contentMargins(.horizontal, margin, for: .scrollContent)
        if behavior == 1 { s.scrollTargetBehavior(.paging) } else if behavior == 2 { s.scrollTargetBehavior(.viewAligned) } else { s }
    }
    var body: some View { if position { scroll.scrollPosition(id: $model.id) } else { scroll } }
}

@MainActor final class Runner {
    let w: UIWindow, box = UIViewController()
    var list: [(String, Pager)] = []
    init(_ w: UIWindow) { self.w = w; w.rootViewController = box; w.makeKeyAndVisible() }
    func start() {
        for (b, bn) in [(0, "free"), (1, "paging"), (2, "aligned")] { for lazy in [true, false] { for (t, p) in [(false, false), (true, false), (true, true)] {
            list.append(("\(bn) \(lazy ? "lazy" : "eager") \(t ? "target" : "-") \(p ? "position" : "-")", Pager(lazy: lazy, target: t, position: p, behavior: b, spacing: 0, margin: 0, model: Model(nil))))
        } } }
        list.append(("aligned lazy target position spacing", Pager(lazy: true, target: true, position: true, behavior: 2, spacing: 10, margin: 0, model: Model(nil))))
        list.append(("aligned lazy target - margin", Pager(lazy: true, target: true, position: false, behavior: 2, spacing: 10, margin: 20, model: Model(nil))))
        list.append(("aligned lazy target position margin", Pager(lazy: true, target: true, position: true, behavior: 2, spacing: 10, margin: 20, model: Model(nil))))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.run(0) }
    }
    func run(_ i: Int) {
        guard i < list.count else { say("ALL DONE"); return }
        let (name, pager) = list[i], host = UIHostingController(rootView: pager)
        box.children.forEach { $0.view.removeFromSuperview(); $0.removeFromParent() }
        box.addChild(host); host.view.frame = CGRect(x: 0, y: 100, width: 300, height: 200); box.view.addSubview(host.view); host.didMove(toParent: box)
        func look(_ step: String) {
            guard let s = scrolls(host.view).first else { say("pager \(name) \(step) no scroll view"); return }
            say("pager \(name) \(step) off=\(f(s.contentOffset.x)) width=\(f(s.bounds.width)) content=\(f(s.contentSize.width)) id=\(pager.model.id.map { "\($0)" } ?? "nil")")
        }
        func resize(_ width: CGFloat, _ step: String, animated: Bool, then: @escaping () -> Void) {
            let change = { host.view.frame.size.width = width; host.view.layoutIfNeeded() }
            if animated { UIView.animate(withDuration: 0.3, animations: change) } else { change() }
            look("\(step) at once")
            DispatchQueue.main.async { look("\(step) next turn") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { look("\(step) settled"); then() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let step = 300 - 2 * pager.margin + pager.spacing
            scrolls(host.view).first?.setContentOffset(CGPoint(x: 3 * step - pager.margin, y: 0), animated: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                look("before")
                resize(700, "wide", animated: true) { resize(300, "back", animated: false) { self.run(i + 1) } }
            }
        }
    }
}

@main final class App: UIResponder, UIApplicationDelegate {
    var window: UIWindow?; var runner: Runner?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds); window = w
        say("system \(UIDevice.current.systemVersion)")
        let r = Runner(w); runner = r; r.start(); return true
    }
}
