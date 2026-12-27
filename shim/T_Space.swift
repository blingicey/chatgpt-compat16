#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// CGF ba1d9ec, ba1eb5c, ba1e5a8. Keep the owners of both LazyState
// properties outside the ID that replaces the TabView.
private enum SpaceKey: Int, CaseIterable { case suggested, favorites, images, all }
private struct SpacePage: Identifiable { let id: SpaceKey }
private struct Folder: Hashable { let id: Int }
private typealias Positions = [SpaceKey: CCScrollPosition]

private final class SpaceProbe: ObservableObject {
    @Published var tab = SpaceKey.suggested
    @Published var pages = SpaceKey.allCases.map { SpacePage(id: $0) }
    @Published var generation = 0
    @Published var owner = 0
    @Published var grid = true
    @Published var empty = false
    @Published var selecting = false
    @Published var open = false
    @Published var query = ""
    var positions: Binding<Positions>?
    var path: Binding<NavigationPath>?
    var visible = Set<Int>()
    var entered = [Int: Int]()
    var exited = Set<Int>()
    var mounted = [SpaceKey: Int]()
}

private struct SpaceStamp: UIViewRepresentable {
    let name: String
    let made: () -> Void
    init(_ name: String, made: @escaping () -> Void = {}) { self.name = name; self.made = made }
    func makeUIView(context: Context) -> UIView {
        made()
        let v = UIView()
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { v.accessibilityIdentifier = "fixture.space." + name }
}

private struct SpacePreview: View {
    struct Load: Equatable { let revision: Int; let pixelWidth: Int }
    let n: Int
    let probe: SpaceProbe
    @CCLazyState private var isVisible = false
    @CCLazyState private var pixelWidth = 0
    @State private var loaded = false

    var body: some View {
        ZStack {
            Color.blue
            Image(systemName: n % 2 == 0 ? "folder" : "play.fill")
            if loaded { SpaceStamp("thumb\(n)") }
        }
        .frame(height: 110)
        .onGeometryChange(for: Int.self, of: { Int($0.size.width) }) { pixelWidth = $0 }
        .onScrollVisibilityChange { flag in
            isVisible = flag
            if flag {
                probe.visible.insert(n)
                probe.entered[n, default: 0] += 1
            } else if probe.visible.remove(n) != nil { probe.exited.insert(n) }
        }
        .onDisappear { isVisible = false }
        .onChange(of: isVisible ? Load(revision: n, pixelWidth: pixelWidth) : nil, initial: true) { _, load in
            loaded = (load?.pixelWidth ?? 0) > 0
        }
    }
}

private struct SpaceFileRow: View {
    let id: Int
    let selecting: Bool
    @CCLazyState private var failedImages = Set<Int>()
    @CCLazyState private var measured: (metrics: Int, offset: CGFloat)? = nil
    var body: some View {
        HStack {
            if selecting { Image(systemName: "checkmark.circle") }
            Text("File").foregroundStyle(Color.primary)
            Spacer()
        }
        .frame(height: 52)
        .background {
            if failedImages.contains(id), measured?.metrics == id {
                SpaceStamp(selecting ? "selected\(id)" : "row\(id)")
            }
        }
        .onAppear { failedImages.insert(id); measured = (id, 0) }
    }
}

private struct SpaceSection: View {
    let section: Int
    let selecting: Bool
    var body: some View {
        CCSection(header: Text("Files")) {
            ForEach(Array(section * 30..<(section + 1) * 30), id: \.self) { id in
                SpaceFileRow(id: id, selecting: selecting)
            }
        }
    }
}

private struct SpaceResults: View {
    let key: SpaceKey
    @ObservedObject var probe: SpaceProbe
    @Binding var position: CCScrollPosition
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 32)
                if probe.empty {
                    CCContentUnavailableView {
                        Label("Empty", systemImage: "folder")
                    } description: { Text("No files") } actions: { Button("Reset") { probe.empty = false } }
                    .background(SpaceStamp("empty"))
                } else if key == .suggested && probe.grid {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                        ForEach(0..<80, id: \.self) { SpacePreview(n: $0, probe: probe) }
                    }
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach([0, 1], id: \.self) { SpaceSection(section: $0, selecting: probe.selecting) }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .background(SpaceStamp("page\(key.rawValue)") { probe.mounted[key, default: 0] += 1 })
        }
        .scrollPosition($position, anchor: .top)
        .scrollDismissesKeyboard(.interactively)
        .g16_scrollBounceBehavior(.always, axes: .vertical)
    }
}

private struct SpaceNavigation: View {
    @ObservedObject var probe: SpaceProbe
    @CCLazyState private var positions: Positions = [:]

    private func binding(_ key: SpaceKey) -> Binding<CCScrollPosition> {
        let map = $positions
        return Binding(get: { map.wrappedValue[key] ?? CCScrollPosition(idType: Int.self) },
                       set: { map.wrappedValue[key] = $0 })
    }

    var body: some View {
        let back: AnyView? = AnyView(Color.white)
        let rows = ccSpaceRows(probe.pages) { key in
            CCTab(value: key) {
                SpaceResults(key: key, probe: probe, position: binding(key))
                    .background(Color.white).toolbarVisibility(.hidden, for: .tabBar)
                    .background { back }
            }
        }
        return TabView(selection: $probe.tab) {
            CCTabContentBuilder<SpaceKey>.Content(content: rows)
        }
        .tabViewStyle(CCTabBarOnlyTabViewStyle())
        .id(probe.generation)
        .contentMargins(.top, 12, for: CCContentMarginPlacement.scrollContent)
        .navigationTitle("Space")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $probe.query, isPresented: $probe.open,
                    placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Find"))
        .onAppear { probe.positions = $positions }
    }
}

private struct SpaceScreen: View {
    @ObservedObject var probe: SpaceProbe
    @CCLazyState private var path = NavigationPath()
    var body: some View {
        NavigationStack(path: $path) {
            SpaceNavigation(probe: probe)
                .navigationDestination(for: Folder.self) { folder in
                    SpaceStamp("folder\(folder.id)").navigationTitle("Folder")
                }
        }
        .onAppear { probe.path = $path }
    }
}

private struct SpaceOwner: View {
    @ObservedObject var probe: SpaceProbe
    var body: some View {
        SpaceScreen(probe: probe).id(probe.owner).background(CCObsPumpView())
    }
}

@MainActor private func spaceMark(_ name: String, in view: UIView) -> UIView? {
    guard let window = view.window, !view.isHidden, view.alpha > 0.01 else { return nil }
    if view.accessibilityIdentifier == "fixture.space." + name {
        var rect = view.convert(view.bounds, to: window).intersection(window.bounds)
        var parent = view.superview
        while let p = parent {
            if p.clipsToBounds { rect = rect.intersection(p.convert(p.bounds, to: window)) }
            parent = p.superview
        }
        if !rect.isEmpty { return view }
    }
    for child in view.subviews {
        if let match = spaceMark(name, in: child) { return match }
    }
    return nil
}

@MainActor @_cdecl("cc_selftest_space16")
public func cc_selftest_space16() {
    let log = CCRoundLog("space16", afterHost: true, timeout: 95)
    let p = SpaceProbe()
    _ = log.host(SpaceOwner(probe: p), staged: true) { w in
        @MainActor func controller<T: UIViewController>(_ type: T.Type, _ base: UIViewController?) -> T? {
            if let v = base as? T { return v }
            for child in base?.children ?? [] {
                if let v = controller(type, child) { return v }
            }
            return nil
        }
        @MainActor func nav() -> UINavigationController? { controller(UINavigationController.self, w.rootViewController) }
        @MainActor func tabs() -> UITabBarController? { controller(UITabBarController.self, nav()?.topViewController) }
        @MainActor func search() -> UISearchController? { nav()?.topViewController?.navigationItem.searchController }
        @MainActor func mark(_ name: String) -> UIView? {
            guard let page = tabs()?.selectedViewController?.view else { return nil }
            return spaceMark(name, in: page)
        }
        @MainActor func scroll() -> UIScrollView? {
            var v = mark("page\(p.tab.rawValue)")
            while let node = v {
                if let s = node as? UIScrollView { return s }
                v = node.superview
            }
            return nil
        }
        @MainActor func ready() -> Bool {
            guard let s = scroll() else { return false }
            return s.contentSize.height > s.bounds.height + 600
        }
        @MainActor func at(_ offset: CGFloat) -> Bool {
            guard let s = scroll() else { return false }
            return abs(s.contentOffset.y - offset) < 3
        }
        @MainActor func position(_ key: SpaceKey) -> CCScrollPosition? { p.positions?.wrappedValue[key] }
        @MainActor func issue(_ key: SpaceKey, _ target: (inout CCScrollPosition) -> Void) {
            var request = position(key) ?? CCScrollPosition(idType: Int.self)
            target(&request)
            p.positions?.wrappedValue[key] = request
        }
        @MainActor func depth(_ n: Int) -> Bool {
            guard let nc = nav(), let top = nc.topViewController, nc.transitionCoordinator == nil,
                  nc.visibleViewController === top, nc.viewControllers.count == n,
                  p.path?.wrappedValue.count == n - 1 else { return false }
            return n == 2 ? spaceMark("folder7", in: top.view) != nil : ready()
        }
        @MainActor func push() { if p.path?.wrappedValue.isEmpty == true { p.path?.wrappedValue.append(Folder(id: 7)) } }
        var old: Binding<Positions>?
        var count = 0
        typealias Step = (String, @MainActor () -> Void, @MainActor () -> Bool)
        let mount: [Step] = [
            ("mount", {}, { depth(1) && tabs()?.viewControllers?.count == 4 && p.positions?.wrappedValue.isEmpty == true }),
            ("thumbnail.in", {}, { p.visible.contains(0) && mark("thumb0") != nil }),
            ("position.point", { issue(.suggested) { $0.scrollTo(x: 0, y: 480) } },
             { position(.suggested)?.point?.y == 480 && at(480) }),
            ("thumbnail.out", {}, { p.exited.contains(0) && !p.visible.contains(0) && p.visible.contains(10) }),
            ("switch", { p.tab = .all }, { ready() && position(.all) == nil && mark("row0") != nil }),
            ("position.second", { issue(.all) { $0.scrollTo(y: 260) } }, { at(260) && position(.suggested)?.point?.y == 480 }),
            ("return", { p.tab = .suggested }, { at(480) && p.positions?.wrappedValue.count == 2 }),
            ("user.write", { if let s = scroll() { ccBeginScrollTest(w, s) } },
             { position(.suggested)?.isPositionedByUser == true && position(.suggested)?.point == nil &&
               position(.all)?.isPositionedByUser == false }),
            ("position.bottom", { issue(.suggested) { $0.scrollTo(edge: .bottom) } }, {
                guard let s = scroll() else { return false }
                return position(.suggested)?.edge == .bottom && at(s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom)
                    && mark("thumb79") != nil
            }),
            ("position.top", { issue(.suggested) { $0.scrollTo(edge: .top) } }, {
                guard let s = scroll() else { return false }
                return at(-s.adjustedContentInset.top) && (p.entered[0] ?? 0) > 1 && mark("thumb0") != nil
            })
        ]
        let content: [Step] = [
            ("list", { p.grid = false }, { mark("row0") != nil && mark("thumb0") == nil }),
            ("selection", { p.selecting = true }, { mark("selected0") != nil && mark("row0") == nil }),
            ("exitSelection", { p.selecting = false }, { mark("row0") != nil && mark("selected0") == nil }),
            ("empty", { p.empty = true }, { mark("empty") != nil && mark("row0") == nil }),
            ("grid", { p.empty = false; p.grid = true }, { mark("thumb0") != nil && mark("empty") == nil }),
            ("search.in", { p.open = true }, { p.open && search()?.isActive == true && search()?.isBeingPresented == false }),
            ("search.out", { search()?.isActive = false }, { !p.open && search()?.isActive == false && depth(1) }),
            ("push", push, { depth(2) }),
            ("back.path", { if p.path?.wrappedValue.count == 1 { p.path?.wrappedValue.removeLast() } }, { depth(1) }),
            ("push.again", push, { depth(2) }),
            ("back.button", { if depth(2) { _ = nav()?.popViewController(animated: true) } }, { depth(1) })
        ]
        let identity: [Step] = [
            ("reorder", { p.pages.reverse(); p.tab = .all }, { at(260) && tabs()?.selectedIndex == 0 }),
            ("drop", { p.pages.removeAll { $0.id == .images } }, { tabs()?.viewControllers?.count == 3 && at(260) }),
            ("remount.tabs", { count = p.mounted[.all] ?? 0; p.generation += 1 },
             { (p.mounted[.all] ?? 0) > count && at(260) && position(.suggested)?.edge == .top }),
            ("remount.owner", { old = p.positions; p.owner += 1 },
             { depth(1) && p.positions?.wrappedValue.isEmpty == true && old?.wrappedValue.count == 2 && !at(260) }),
            ("stale.binding", { old?.wrappedValue[.all] = CCScrollPosition(idType: Int.self, edge: .bottom) },
             { old?.wrappedValue[.all]?.edge == .bottom && p.positions?.wrappedValue.isEmpty == true && !at(260) })
        ]
        @MainActor func run(_ steps: ArraySlice<Step>) {
            guard !w.isHidden else { return }
            guard let step = steps.first else { old = nil; p.positions = nil; p.path = nil; log.done(); return }
            log.trace(step.0)
            step.1()
            @MainActor func poll(_ left: Int) {
                guard !w.isHidden else { return }
                let ok = step.2()
                if ok || left == 0 {
                    let y = scroll()?.contentOffset.y ?? -999
                    let info = "tab=\(p.tab.rawValue) y=\(y) keys=\(p.positions?.wrappedValue.count ?? -1) stack=\(nav()?.viewControllers.count ?? -1) path=\(p.path?.wrappedValue.count ?? -1) visible=\(p.visible.count)"
                    log.check(ok, step.0, "page, state and layout agree", info)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { run(steps.dropFirst()) }
                } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll(left - 1) } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { poll(54) }
        }
        log.afterInitialLayout(in: w) { run((mount + content + identity)[...]) }
    }
}
#endif
