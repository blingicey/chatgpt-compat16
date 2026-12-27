#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// The Library's page container, in the shape of its body type in 1.2026.342 (CGF +0xaea1fc2):
// NavigationStack(path:) { TabView(selection:) { ForEach { Tab(value:) } }.tabViewStyle(.tabBarOnly) ... }
// with a one byte selection enum, hidden tab bar, content margins and a header drawn over an anchor preference.
// Before the fix the first layout aborts: "invalid value type for attribute".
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
    var changes: [CCSpaceTab] = []
    var headerWidth: CGFloat = 0
}

private struct CCSpaceMark: UIViewRepresentable {
    let name: String
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) { view.accessibilityIdentifier = "space." + name }
}

// ForEach's iOS 16 initializer requires View elements (see T_TabRows): the row is a representable by type,
// the page it contributes is the real SwiftUI content.
private struct CCSpaceRow: UIViewRepresentable, CCTabContent {
    typealias TabValue = CCSpaceTab
    let value: CCSpaceTab
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) {}
    var _identifiedView: some View {
        CCTab(value: value) {
            ScrollView {
                LazyVStack {
                    CCSpaceMark(name: "\(value)").frame(height: 40)
                    ForEach(0..<30, id: \.self) { Text("Row \($0)").frame(maxWidth: .infinity) }
                }
            }
            .anchorPreference(key: CCSpaceHeaderTop.self, value: .topLeading) { $0 }
            .toolbarVisibility(.hidden, for: .tabBar)
            .background(Color.white)
        }._identifiedView
    }
}

private struct CCSpaceDetail: View {
    @ObservedObject var state: CCSpaceState
    var body: some View {
        let rows = ForEach(state.pages) { CCSpaceRow(value: $0.id) }
        return TabView(selection: $state.tab) {
            CCTabContentBuilder<CCSpaceTab>.Content(content: rows)
        }
        .tabViewStyle(CCTabBarOnlyTabViewStyle())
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

@MainActor @_cdecl("cc_selftest_tabstyle")
public func cc_selftest_tabstyle() {
    let log = CCRoundLog("tabstyle", afterHost: true, timeout: 40), state = CCSpaceState()
    _ = log.host(CCSpaceRoot(state: state), staged: true) { window in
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
        typealias Step = (name: String, act: @MainActor () -> Void, ready: @MainActor () -> Bool)
        var steps: [Step] = [("mounted", {}, { shown("recent") && shown("header") })]
        for tab in [CCSpaceTab.files, .spaces, .images, .recent] {
            steps.append(("select.\(tab)", { state.tab = tab }, { shown("\(tab)") }))
        }
        steps += [
            ("folder", { state.path.append(7) }, { shown("folder7") }),
            ("back", { state.path.removeLast() }, { shown("recent") && !shown("folder7") }),
            ("fewerPages", { state.pages.removeAll { $0.id == .images } }, { shown("recent") }),
            ("remount", { state.generation += 1; state.tab = .files }, { shown("files") })
        ]
        @MainActor func run(_ rest: ArraySlice<Step>) {
            guard let step = rest.first else {
                let bar = CCRoundLog.find(UITabBar.self, in: window)
                log.check(bar == nil || bar!.isHidden || bar!.frame.minY >= window.bounds.maxY, "tabBar", "hidden",
                          "\(bar.map { "\($0.frame) hidden=\($0.isHidden)" } ?? "none")")
                log.check(state.headerWidth == window.bounds.width, "header", "\(window.bounds.width)", "\(state.headerWidth)")
                log.check(state.changes.first == .recent && state.changes.last == .files, "onChange", "recent ... files", "\(state.changes)")
                log.done()
                return
            }
            log.trace(step.name)
            step.act()
            @MainActor func poll(_ left: Int) {
                if step.ready() || left == 0 {
                    log.check(step.ready(), step.name, "visible", "recent=\(shown("recent")) files=\(shown("files")) images=\(shown("images")) spaces=\(shown("spaces")) header=\(shown("header")) folder=\(shown("folder7"))")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { run(rest.dropFirst()) }
                } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll(left - 1) } }
            }
            poll(60)
        }
        run(steps[...])
    }
}
#endif
