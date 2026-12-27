#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// The Library's page container, in the shape of its body type in 1.2026.342 (CGF +0xaea1fc2):
// NavigationStack(path:) { TabView(selection:) { ForEach { Tab(value:) } }.tabViewStyle(.tabBarOnly) ... }
// with a one byte selection enum, hidden tab bar, content margins and a header drawn over an anchor preference.
// Before the fix the first layout aborts: "invalid value type for attribute".
// tabstylesys is the control: the same page with the system's own style, so a difference is ours and the rest is iOS 16.
private enum CCSpaceTab: Hashable, CaseIterable { case recent, files, images, spaces }

private struct CCSpacePage: Identifiable { let id: CCSpaceTab }

private struct CCSpaceHeaderTop: PreferenceKey {
    static let defaultValue: Anchor<CGPoint>? = nil
    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) { value = value ?? nextValue() }
}

private final class CCSpaceState: ObservableObject {
    @Published var tab = CCSpaceTab.recent
    @Published var path = NavigationPath()
    @Published var pages = CCSpaceTab.allCases.map { CCSpacePage(id: $0) }
    @Published var generation = 0
    let system: Bool
    init(system: Bool) { self.system = system }
    var changes: [CCSpaceTab] = []
    var made: [String: Int] = [:]
    var headerWidth: CGFloat = 0
}

private struct CCSpaceMark: UIViewRepresentable {
    let name: String
    var made: () -> Void = {}
    func makeUIView(context: Context) -> UIView { made(); return UIView() }
    func updateUIView(_ view: UIView, context: Context) { view.accessibilityIdentifier = "space." + name }
}

// The app's own element type: ForEach directly over Tab (its iOS 18 initializer takes TabContent), dispatched through
// ForEach: TabContent and Tab: TabContent. The iOS 16 initializer wants View elements, so build it over a wrapper with
// Tab as its only field and reinterpret it: ForEach stores the data, a closure with an indirect result and the id key
// path, and none of them depends on the element type.
private struct CCSpaceWrap<ID: Hashable, V: View>: View {
    let tab: CCTab<ID, V, EmptyView>
    var body: EmptyView { EmptyView() }
}

@MainActor func ccSpaceRows<P: Identifiable, V: View>(_ pages: [P], _ make: @escaping (P) -> CCTab<P.ID, V, EmptyView>)
    -> ForEach<[P], P.ID, CCTab<P.ID, V, EmptyView>> {
    unsafeBitCast(ForEach(pages) { CCSpaceWrap(tab: make($0)) },
                  to: ForEach<[P], P.ID, CCTab<P.ID, V, EmptyView>>.self)
}

private struct CCSpacePageView: View {
    let tab: CCSpaceTab
    let state: CCSpaceState
    var body: some View {
        ScrollView {
            LazyVStack {
                CCSpaceMark(name: "\(tab)", made: { state.made["\(tab)", default: 0] += 1 }).frame(height: 40)
                ForEach(0..<30, id: \.self) { Text("Row \($0)").frame(maxWidth: .infinity) }
            }
        }
        .anchorPreference(key: CCSpaceHeaderTop.self, value: .topLeading) { $0 }
    }
}

private struct CCSpaceDetail: View {
    @ObservedObject var state: CCSpaceState
    private var tabs: some View {
        let back: AnyView? = state.path.isEmpty ? AnyView(Color.white) : nil
        let rows = ccSpaceRows(state.pages) { page in
            let tab = page.id
            return CCTab(value: tab) {
                CCSpacePageView(tab: tab, state: state)
                    .background(Color.white)
                    .toolbarVisibility(.hidden, for: .tabBar)
                    .background { back }
            }
        }
        return TabView(selection: $state.tab) {
            CCTabContentBuilder<CCSpaceTab>.Content(content: rows)
        }
    }
    @ViewBuilder private var styled: some View {
        if state.system { tabs.tabViewStyle(DefaultTabViewStyle()) } else { tabs.tabViewStyle(CCTabBarOnlyTabViewStyle()) }
    }
    var body: some View {
        styled
        .id(state.generation)
        .contentMargins(.top, 44, for: CCContentMarginPlacement.scrollContent)
        .overlayPreferenceValue(CCSpaceHeaderTop.self) { anchor in
            GeometryReader { g in
                if let anchor {
                    CCSpaceMark(name: "header").frame(height: 44)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { state.headerWidth = $0 }
                        .offset(y: max(0, g[anchor].y))
                        .allowsHitTesting(false)
                }
            }.clipped()
        }
        .animation(.default, value: state.path.isEmpty)
        .onChange(of: state.tab, initial: true) { _, value in state.changes.append(value) }
    }
}

private struct CCSpaceRoot: View {
    @ObservedObject var state: CCSpaceState
    var body: some View {
        NavigationStack(path: $state.path) {
            CCSpaceDetail(state: state)
                .navigationTitle("Space").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("New") {} } }
                .navigationDestination(for: Int.self) { n in CCSpaceMark(name: "folder\(n)") }
        }
    }
}

// No CC tab content, wrapper cast, style or back-deployed view modifiers.
// Keep the same selection, destination, page view and timing as the other arms.
private struct CCSpaceSystemRoot: View {
    @ObservedObject var state: CCSpaceState
    var body: some View {
        NavigationStack(path: $state.path) {
            TabView(selection: $state.tab) {
                ForEach(state.pages) { page in
                    CCSpacePageView(tab: page.id, state: state)
                        .background(Color.white)
                        .toolbar(.hidden, for: .tabBar)
                        .tabItem { EmptyView() }.tag(page.id)
                }
            }
            .tabViewStyle(DefaultTabViewStyle())
            .id(state.generation)
            .overlayPreferenceValue(CCSpaceHeaderTop.self) { anchor in
                GeometryReader { geometry in
                    if let anchor {
                        CCSpaceMark(name: "header").frame(height: 44)
                            .onAppear { state.headerWidth = geometry.size.width }
                            .offset(y: max(0, geometry[anchor].y))
                            .allowsHitTesting(false)
                    }
                }.clipped()
            }
            .animation(.default, value: state.path.isEmpty)
            .onAppear { if state.changes.isEmpty { state.changes.append(state.tab) } }
            .onChange(of: state.tab) { state.changes.append($0) }
            .navigationTitle("Space").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("New") {} } }
            .navigationDestination(for: Int.self) { n in CCSpaceMark(name: "folder\(n)") }
        }
    }
}

private struct CCSpaceEarlyBack: Equatable {
    let animating: Bool
    let stack, path: Int
    let folder: Bool
    var report: String { "animating=\(animating) stack=\(stack) path=\(path) folder=\(folder)" }
    @MainActor static var native: Self?
}

@MainActor @_cdecl("cc_selftest_spacenative")
public func cc_selftest_spacenative() { ccSpaceTest("spacenative", system: true, native: true) }

@MainActor @_cdecl("cc_selftest_tabstyle")
public func cc_selftest_tabstyle() { ccSpaceTest("tabstyle", system: false) }

@MainActor @_cdecl("cc_selftest_tabstylesys")
public func cc_selftest_tabstylesys() { ccSpaceTest("tabstylesys", system: true) }

@MainActor private func ccSpaceTest(_ name: String, system: Bool, native: Bool = false) {
    let log = CCRoundLog(name, afterHost: true, timeout: 60), state = CCSpaceState(system: system)
    let root = native ? AnyView(CCSpaceSystemRoot(state: state)) : AnyView(CCSpaceRoot(state: state))
    _ = log.host(root, staged: true) { window in
        @MainActor func frame(_ name: String) -> CGRect? {
            func walk(_ v: UIView) -> UIView? {
                if v.isHidden || v.alpha < 0.01 { return nil }
                if v.accessibilityIdentifier == "space." + name { return v }
                for s in v.subviews { if let r = walk(s) { return r } }
                return nil
            }
            return walk(window).map { $0.convert($0.bounds, to: window) }
        }
        @MainActor func shown(_ name: String) -> Bool {
            guard let r = frame(name) else { return false }
            return r.width > 0 && window.bounds.intersects(r)
        }
        @MainActor func controller<C: UIViewController>(_ type: C.Type) -> C? {
            func walk(_ c: UIViewController?) -> C? {
                guard let c else { return nil }
                if let n = c as? C { return n }
                for child in c.children { if let r = walk(child) { return r } }
                return nil
            }
            return walk(window.rootViewController)
        }
        @MainActor func navigation() -> UINavigationController? { controller(UINavigationController.self) }
        @MainActor func pages() -> Int { controller(UITabBarController.self)?.viewControllers?.count ?? -1 }
        @MainActor func selected() -> Bool {
            guard let tabs = controller(UITabBarController.self),
                  let index = state.pages.firstIndex(where: { $0.id == state.tab }),
                  let list = tabs.viewControllers, list.indices.contains(index) else { return false }
            return tabs.selectedIndex == index && tabs.selectedViewController === list[index]
        }
        @MainActor func made(_ name: String) -> Int { state.made[name] ?? 0 }
        // A stack that is still animating may drop a path change, so each navigation step waits for its transition.
        @MainActor func depth(_ n: Int) -> Bool {
            guard let nav = navigation() else { return false }
            return nav.viewControllers.count == n && nav.transitionCoordinator == nil && state.path.count == n - 1
        }
        typealias Step = (name: String, act: @MainActor () -> Void, ready: @MainActor () -> Bool)
        var steps: [Step] = [("mounted", {}, { shown("recent") && shown("header") && pages() == 4 })]
        for tab in [CCSpaceTab.files, .spaces, .images, .recent] {
            steps.append(("select.\(tab)", { state.tab = tab }, { shown("\(tab)") }))
        }
        steps += [
            ("folder", { state.path.append(7) }, { shown("folder7") && depth(2) }),
            ("back", { if state.path.count == 1 { state.path.removeLast() } }, { shown("recent") && !shown("folder7") && depth(1) }),
            ("folderAgain", { state.path.append(7) }, { shown("folder7") && depth(2) }),
            ("backButton", { _ = navigation()?.popViewController(animated: true) },
             { shown("recent") && !shown("folder7") && depth(1) }),
            ("fewerPages", { state.pages.removeAll { $0.id == .images } },
             { shown("recent") && pages() == 3 && made("recent") == 1 }),
            ("remount", { state.generation += 1; state.tab = .files }, { shown("files") && pages() == 3 && made("files") == 2 })
        ]
        @MainActor func run(_ rest: ArraySlice<Step>) {
            guard !window.isHidden else { return }
            guard let step = rest.first else {
                let bar = controller(UITabBarController.self)?.tabBar
                log.check(bar.map { $0.isHidden || $0.frame.minY >= window.bounds.maxY } ?? false, "tabBar", "hidden",
                          "\(bar.map { "\($0.frame) hidden=\($0.isHidden)" } ?? "none")")
                let liveWidth = frame("header")?.width ?? 0
                log.check(shown("header") && liveWidth == window.bounds.width && state.headerWidth == liveWidth,
                          "header", "\(window.bounds.width)", "current=\(liveWidth) observed=\(state.headerWidth)")
                let changes = state.changes.map { "\($0)" }.joined(separator: ",")
                log.check(changes == "recent,files,spaces,images,recent,files", "onChange", "each selection once", changes)
                // Capture the native result first. The shim arms must agree when run with spacenative.
                state.path.append(7)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    guard !window.isHidden else { return }
                    let animating = navigation()?.transitionCoordinator != nil
                    if !state.path.isEmpty { state.path.removeLast() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        guard !window.isHidden else { return }
                        let result = CCSpaceEarlyBack(animating: animating, stack: navigation()?.viewControllers.count ?? -1,
                                                      path: state.path.count, folder: shown("folder7"))
                        log.trace("early.back " + result.report)
                        if native {
                            CCSpaceEarlyBack.native = result
                            log.check(result.animating && result.path == 0 &&
                                      ((result.stack == 1 && !result.folder) || (result.stack == 2 && result.folder)),
                                      "control", "observed push in flight and settled stack", result.report)
                        } else if let control = CCSpaceEarlyBack.native {
                            log.check(result == control, "early.match", control.report, result.report)
                        }
                        log.done()
                    }
                }
                return
            }
            log.trace(step.name)
            step.act()
            @MainActor func poll(_ left: Int) {
                guard !window.isHidden else { return }
                let ready = step.ready() && (!state.path.isEmpty || selected())
                if ready || left == 0 {
                    log.check(ready, step.name, "visible and selected", "selected=\(selected()) recent=\(shown("recent")) files=\(shown("files")) images=\(shown("images")) spaces=\(shown("spaces")) header=\(shown("header")) folder=\(shown("folder7")) stack=\(navigation()?.viewControllers.count ?? -1) path=\(state.path.count) pages=\(pages()) made=\(state.made.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ","))")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { run(rest.dropFirst()) }
                } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll(left - 1) } }
            }
            poll(60)
        }
        run(steps[...])
    }
}

// The early path change of the tests above without one compatibility type: is it iOS 16 itself?
private struct CCPlainRoot: View {
    @ObservedObject var state: CCSpaceState
    var body: some View {
        NavigationStack(path: $state.path) {
            TabView(selection: $state.tab) {
                ForEach(state.pages) { page in CCSpaceMark(name: "\(page.id)").tabItem { EmptyView() }.tag(page.id) }
            }
            .navigationTitle("Space").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Int.self) { n in CCSpaceMark(name: "folder\(n)") }
        }
    }
}

@MainActor @_cdecl("cc_selftest_earlyback")
public func cc_selftest_earlyback() {
    let log = CCRoundLog("earlyback", afterHost: true, timeout: 20), state = CCSpaceState(system: true)
    _ = log.host(CCPlainRoot(state: state), staged: true) { window in
        @MainActor func navigation(_ c: UIViewController?) -> UINavigationController? {
            guard let c else { return nil }
            if let n = c as? UINavigationController { return n }
            for child in c.children { if let r = navigation(child) { return r } }
            return nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            state.path.append(7)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                let animating = navigation(window.rootViewController)?.transitionCoordinator != nil
                state.path.removeLast()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    let stack = navigation(window.rootViewController)?.viewControllers.count ?? -1
                    // Not judged: the line says what the system does.
                    log.check(stack > 0, "navigation", "a stack", "animating=\(animating) stack=\(stack) path=\(state.path.count)")
                    log.done()
                }
            }
        }
    }
}
#endif
