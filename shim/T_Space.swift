#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// CGF ba1d9ec, ba1eb5c, ba1e5a8. Keep the owners of both LazyState
// properties outside the ID that replaces the TabView.
private enum SpaceKey: Int, CaseIterable { case suggested, favorites, images, all }
private struct SpacePage: Identifiable { let id: SpaceKey }
private struct SpaceContentPage<V: View>: Identifiable { let id: SpaceKey; let content: V }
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
                .modifier(CC_LayoutDirectionBehaviorEffect(behavior: .mirrors))
                .accessibilityValue(Text("File"), isEnabled: true)
            if loaded { SpaceStamp("thumb\(n)") }
        }
        .frame(height: 110)
        .overlay {
            GeometryReader { g in
                let space = CCNamedCoordinateSpace.scrollView(axis: .vertical)
                let width = g.bounds(of: space)?.width ?? g.size.width
                let shape = RoundedRectangle(cornerRadius: 8)
                if n.isMultiple(of: 2) {
                    CCStrokeBorderShapeView(shape: shape, style: Color.gray, strokeStyle: StrokeStyle(lineWidth: 1),
                                            isAntialiased: true, background: EmptyView())
                        .frame(width: width)
                } else {
                    CCStrokeShapeView(shape: shape, style: Color.gray, strokeStyle: StrokeStyle(lineWidth: 1),
                                      isAntialiased: true, background: EmptyView())
                }
            }
        }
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
        // Both tab owners call 3090b6c (Never) then 3090744 (top)
        // before 954e2e8 builds the per-key Binding(get:set:).
        let initial = CCScrollPosition(idType: Never.self, edge: .top)
        return Binding(get: { map.wrappedValue[key] ?? initial },
                       set: { map.wrappedValue[key] = $0 })
    }

    var body: some View {
        let back: AnyView? = AnyView(Color.white)
        let pages = probe.pages.map { page in
            SpaceContentPage(id: page.id, content: SpaceResults(key: page.id, probe: probe, position: binding(page.id)))
        }
        let rows = ccSpaceRows(pages) { page in
            CCTab(value: page.id) {
                page.content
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
        .toolbar(removing: CCToolbarDefaultItemKind.sidebarToggle)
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
    guard let window = (view as? UIWindow) ?? view.window, !view.isHidden, view.alpha > 0.01 else { return nil }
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
            var request = position(key) ?? CCScrollPosition(idType: Never.self, edge: .top)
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
                    let info = "tab=\(p.tab.rawValue) y=\(y) keys=\(p.positions?.wrappedValue.count ?? -1) stack=\(nav()?.viewControllers.count ?? -1) path=\(p.path?.wrappedValue.count ?? -1) visible=\(p.visible.count) pages=\(p.pages.count) controllers=\(tabs()?.viewControllers?.count ?? -1) selected=\(tabs()?.selectedIndex ?? -1)"
                    log.check(ok, step.0, "page, state and layout agree", info)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { run(steps.dropFirst()) }
                } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll(left - 1) } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { poll(54) }
        }
        log.afterInitialLayout(in: w) { run((mount + content + identity)[...]) }
    }
}

// Invoke both normally dormant graph defaults with real SwiftUI inputs.
// A child below EmptyModifier must still update when the parent changes.
private struct SpaceGraph: View {
    var body: EmptyView { EmptyView() }
    let layout = HStackLayout()
    let effect = CCEmptyVisualEffect()
    let child: SpaceStamp

    nonisolated static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        _ = HStackLayout.g16__makeLayoutView(root: view[\.layout], inputs: inputs) { _, _ in
            // The empty layout default must not request any child list.
            preconditionFailure("unexpected layout children in spacegraph")
        }
        return CCEmptyVisualEffect._makeVisualEffect(effect: view[\.effect], inputs: inputs) { _, childInputs in
            SpaceStamp._makeView(view: view[\.child], inputs: childInputs)
        }
    }
}

private struct SpaceGraphOwner: View {
    @ObservedObject var p: SpaceProbe
    var body: some View {
        SpaceGraph(child: SpaceStamp(p.grid ? "before" : "after"))
            .frame(width: 100, height: 50)
    }
}

@MainActor @_cdecl("cc_selftest_spacegraph")
public func cc_selftest_spacegraph() {
    let log = CCRoundLog("spacegraph", afterHost: true, timeout: 20), p = SpaceProbe()
    func sameLayout<T: Hashable>(_ type: T.Type) -> Bool {
        typealias A = _TabViewValue<CCTabBarOnlyTabViewStyle, T>
        typealias B = _TabViewValue<DefaultTabViewStyle, T>
        return MemoryLayout<A>.size == MemoryLayout<B>.size && MemoryLayout<A>.stride == MemoryLayout<B>.stride
            && MemoryLayout<A>.alignment == MemoryLayout<B>.alignment
    }
    struct Wide: Hashable { let text: String; let ids: [Int]; let n: UUID }
    log.check(sameLayout(SpaceKey.self) && sameLayout(Int.self) && sameLayout(Wide.self), "style.layout",
              "matching size, alignment and stride", "enum, integer and reference-bearing selection")
    _ = log.host(SpaceGraphOwner(p: p), staged: true) { w in
        log.afterInitialLayout(in: w) {
            let child = spaceMark("before", in: w)
            log.check(child != nil, "defaults", "forwarded child", "mounted=\(child != nil)")
            p.grid = false
            log.afterInitialLayout(in: w) {
                let next = spaceMark("after", in: w)
                log.check(next != nil && next === child && spaceMark("before", in: w) == nil,
                          "update", "same child, new value", "mounted=\(next != nil)")
                log.done()
            }
        }
    }
}

private final class SpaceMenuModel: ObservableObject {
    @Published var reversed = false
    @Published var filtered = false
}

private struct SpaceMenus: View {
    @ObservedObject var m: SpaceMenuModel

    @ViewBuilder private var actions: some View {
        CCSection(header: Text("Display")) {
            Menu("Sort") {
                Button("Reverse") { m.reversed.toggle() }
                Button("Reset") { m.reversed = false }
            }
            Menu("Filter") {
                Button("Favorites") { m.filtered.toggle() }
            }
        }
    }

    var body: some View {
        VStack {
            Menu { actions } label: { Label("Options", systemImage: "ellipsis") }
            Color.teal.frame(height: 70).background(SpaceStamp("options"))
                .contextMenu { actions }
            Color.indigo.frame(height: 70).background(SpaceStamp("card"))
                .contextMenu {
                    Button("Select") { m.filtered = true }
                } preview: {
                    VStack { Image(systemName: "folder"); SpaceStamp("preview") }.frame(width: 120, height: 120)
                }
            let ids = m.filtered ? [2] : (m.reversed ? [3, 2, 1] : [1, 2, 3])
            ForEach(ids, id: \.self) { id in
                SpaceStamp("id\(id)").frame(height: 36)
                    .accessibilityLabel(Text("File"), isEnabled: true)
                    .accessibilityValue(Text("Selected"), isEnabled: m.filtered)
            }
        }
    }
}

// Fetch the native action tree at the marked row. Exercise the actual
// SwiftUI closures through UIControl without manufacturing a touch.
@MainActor @_cdecl("cc_selftest_spacemenu")
public func cc_selftest_spacemenu() {
    let log = CCRoundLog("spacemenu", afterHost: true, timeout: 25), m = SpaceMenuModel()
    _ = log.host(SpaceMenus(m: m), staged: true) { w in
        @MainActor func config(_ id: String) -> UIContextMenuConfiguration? {
            guard let card = spaceMark(id, in: w) else { return nil }
            let point = card.convert(CGPoint(x: card.bounds.midX, y: card.bounds.midY), to: w)
            func walk(_ view: UIView) -> UIContextMenuConfiguration? {
                let local = view.convert(point, from: w)
                if view.bounds.contains(local) {
                    for case let i as UIContextMenuInteraction in view.interactions {
                        if let c = i.delegate?.contextMenuInteraction(i, configurationForMenuAtLocation: local) { return c }
                    }
                }
                for child in view.subviews { if let c = walk(child) { return c } }
                return nil
            }
            return walk(w)
        }
        @MainActor func actions(_ c: UIContextMenuConfiguration?) -> [UIAction] {
            guard let c, c.responds(to: NSSelectorFromString("actionProvider")),
                  let block = c.value(forKey: "actionProvider") else { return [] }
            typealias Provider = @convention(block) ([UIMenuElement]) -> UIMenu?
            func flatten(_ item: UIMenuElement) -> [UIAction] {
                if let action = item as? UIAction { return [action] }
                return (item as? UIMenu)?.children.flatMap(flatten) ?? []
            }
            return unsafeBitCast(block as AnyObject, to: Provider.self)([]).map(flatten) ?? []
        }
        @MainActor func tap(_ action: UIAction?) {
            guard let action else { return }
            let button = UIButton()
            button.addAction(action, for: .touchUpInside)
            button.sendActions(for: .touchUpInside)
        }
        @MainActor func y(_ id: Int) -> CGFloat? {
            guard let v = spaceMark("id\(id)", in: w) else { return nil }
            return v.convert(v.bounds, to: w).minY
        }
        log.afterInitialLayout(in: w) {
            let card = config("card")
            var preview = false
            if let card, card.responds(to: NSSelectorFromString("previewProvider")),
               let block = card.value(forKey: "previewProvider") {
                typealias Provider = @convention(block) () -> UIViewController?
                if let vc = unsafeBitCast(block as AnyObject, to: Provider.self)() {
                    vc.view.frame = CGRect(x: 0, y: 0, width: 120, height: 120)
                    w.addSubview(vc.view)
                    vc.view.layoutIfNeeded()
                    preview = spaceMark("preview", in: vc.view) != nil
                    vc.view.removeFromSuperview()
                }
            }
            let items = actions(card)
            log.check(preview && !items.isEmpty, "preview", "preview content and action", "preview=\(preview) items=\(items.count)")
            let first = actions(config("options"))
            log.check(first.count >= 3 && (y(1) ?? 1) < (y(3) ?? 0), "options", "sort and filter menus", "items=\(first.count)")
            tap(first.first { $0.title == "Reverse" })
            log.afterInitialLayout(in: w) {
                log.check(m.reversed && (y(3) ?? 1) < (y(1) ?? 0), "sort", "reversed row order", "state=\(m.reversed)")
                tap(actions(config("options")).first { $0.title == "Favorites" })
                log.afterInitialLayout(in: w) {
                    log.check(m.filtered && y(1) == nil && y(2) != nil && y(3) == nil,
                              "filter", "only favorite visible", "state=\(m.filtered)")
                    log.done()
                }
            }
        }
    }
}

private enum FillsColumn: CCContainerValueKey { static let defaultValue: Bool? = nil }
private extension CCContainerValues {
    var fillsColumn: Bool? {
        get { self[FillsColumn.self] }
        set { self[FillsColumn.self] = newValue }
    }
}

private struct SpaceFilter<Option: Hashable>: View {
    let name: String
    let options: [Option]
    @Binding var selected: Set<Option>
    var body: some View {
        if !options.isEmpty {
            CCSection(header: Text(name).textCase(nil)) {
                ForEach(options, id: \.self) { key in
                    Button {
                        if !selected.insert(key).inserted { selected.remove(key) }
                    } label: {
                        HStack {
                            Label("Choice", systemImage: "folder")
                            Spacer()
                            if selected.contains(key) { Image(systemName: "checkmark") }
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.primary)
                    .background(SpaceStamp(name + (selected.contains(key) ? ".on" : ".off")))
                }
            }
            .containerValue(\.fillsColumn, true)
        }
    }
}

private struct SpaceShelf: View {
    @ObservedObject var p: SpaceProbe
    @State private var keys = Set<SpaceKey>()
    @State private var owners = Set<Int>()
    @State private var sources = Set<String>()

    private func chunks(_ children: CCSubviewsCollection) -> [CCSubviewsCollectionSlice] {
        stride(from: children.startIndex, to: children.endIndex, by: 2).map {
            children[$0..<min($0 + 2, children.endIndex)]
        }
    }

    var body: some View {
        VStack {
            ScrollView(.horizontal) {
                Group(subviews: ForEach(p.pages) { page in
                    SpaceStamp("shelf\(page.id.rawValue)").frame(width: 64, height: 38)
                }) { children in
                    HStack {
                        ForEach(chunks(children), id: \.first?.id) { slice in
                            VStack { ForEach(slice) { $0 } }
                                .containerRelativeFrame(.horizontal) { size, _ in size / 2 }
                        }
                    }
                }
            }
            .frame(height: 110)
            .scrollClipDisabled()
            .contentMargins(.horizontal, 8, for: CCContentMarginPlacement.scrollContent)
            Form {
                SpaceFilter(name: "kind", options: [SpaceKey.images], selected: $keys)
                SpaceFilter(name: "owner", options: [1], selected: $owners)
                SpaceFilter(name: "source", options: ["local"], selected: $sources)
            }
            .onChange(of: p.selecting, initial: true) {
                keys = p.selecting ? [.images] : []
                owners = p.selecting ? [1] : []
                sources = p.selecting ? ["local"] : []
            }
        }
    }
}

@MainActor @_cdecl("cc_selftest_spaceshelf")
public func cc_selftest_spaceshelf() {
    let p = SpaceProbe(), log = CCRoundLog("spaceshelf", afterHost: true, timeout: 20)
    _ = log.host(SpaceShelf(p: p), staged: true) { w in
        let filters = ["kind", "owner", "source"]
        let steps = [4, 3, 0, 1, 4]
        @MainActor func step(_ i: Int) {
            guard i < steps.count else { log.done(); return }
            let count = steps[i]
            p.pages = SpaceKey.allCases.prefix(count).map { SpacePage(id: $0) }
            p.selecting = i % 2 == 1
            @MainActor func poll(_ n: Int) {
                guard !w.isHidden else { return }
                let visible = (0..<4).filter { spaceMark("shelf\($0)", in: w) != nil }
                let modes = filters.filter { spaceMark($0 + (p.selecting ? ".on" : ".off"), in: w) != nil }
                let ok = visible == Array(0..<count) && modes.count == 3
                if ok || n == 0 {
                    log.check(ok, "slice\(i)", "\(count) cards, three filters", "ids=\(visible) filters=\(modes.count)")
                    step(i + 1)
                } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { poll(n - 1) } }
            }
            log.afterInitialLayout(in: w) { poll(35) }
        }
        step(0)
    }
}

// SpaceTabControls -> FloatingSearchBar -> FloatingAccessorySearchBar.
// The app has its own field in addition to the native navigation search
// exercised above. No dictation, text entry, or first-responder override.
private struct SpaceFloatingField: View {
    @Binding var query: String
    @Binding var requested: Bool?
    @Binding var dictation: Bool
    @FocusState private var focused: Bool
    @CCLazyState private var insets = EdgeInsets()
    @CCLazyState private var keyboardVisible = false
    @CCLazyState private var duration: Double = 0
    @CCLazyState private var animation: Animation? = nil

    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .contentShape(ContentShapeKinds.accessibility, Rectangle())
            TextField("Find", text: $query).focused($focused)
            Button("Close") { requested = false }
        }
        .padding(insets)
        .modifier(CC_GeometryGroupEffect())
        .background(SpaceStamp(focused ? "editing" : "idle"))
        .onChange(of: requested, initial: true) { _, value in
            if let value { focused = value }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            let info = note.userInfo
            duration = (info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0
            animation = .easeInOut(duration: duration)
            keyboardVisible = (info?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect)?.intersects(UIScreen.main.bounds) == true
        }
        .onDisappear { focused = false; requested = nil }
    }
}

private final class SpaceFocus: ObservableObject {
    @Published var requested: Bool?
    @Published var show = false
    @Published var query = ""
    @Published var dictation = false
}

private struct SpaceFloatingOwner: View {
    @ObservedObject var model: SpaceFocus
    var body: some View {
        NavigationStack {
            ScrollView { Color.gray.frame(height: 1200) }
                .overlay(alignment: .bottom) {
                    if model.show {
                        SpaceFloatingField(query: $model.query, requested: $model.requested, dictation: $model.dictation)
                            .padding().transition(AnyTransition(CCOpacityTransition()))
                    }
                }
        }
        .background(CCObsPumpView())
    }
}

@MainActor @_cdecl("cc_selftest_spacefield")
public func cc_selftest_spacefield() {
    let p = SpaceFocus(), log = CCRoundLog("spacefield", afterHost: true, timeout: 30)
    _ = log.host(SpaceFloatingOwner(model: p), staged: true) { w in
        weak var previous = w.windowScene?.windows.first(where: { $0.isKeyWindow && $0 !== w })
        w.makeKey()
        @MainActor func field() -> UITextField? { CCRoundLog.find(UITextField.self, in: w) }
        typealias Step = (String, @MainActor () -> Void, @MainActor () -> Bool)
        let steps: [Step] = [
            ("attach", { p.show = true }, { field() != nil && spaceMark("idle", in: w) != nil }),
            ("enter", { p.requested = true }, { field()?.isFirstResponder == true && spaceMark("editing", in: w) != nil }),
            ("leave", { p.requested = false }, { field()?.isFirstResponder == false && spaceMark("idle", in: w) != nil }),
            ("detach", { p.show = false }, { field() == nil && p.requested == nil }),
            ("reattach", { p.show = true }, { field()?.isFirstResponder == false && spaceMark("idle", in: w) != nil })
        ]
        @MainActor func run(_ i: Int) {
            guard i < steps.count else { previous?.makeKey(); log.done(); return }
            let step = steps[i]
            step.1()
            @MainActor func poll(_ left: Int) {
                guard !w.isHidden else { previous?.makeKey(); return }
                if step.2() || left == 0 {
                    log.check(step.2(), step.0, "field and focus agree",
                              "attached=\(field() != nil) focused=\(field()?.isFirstResponder == true)")
                    run(i + 1)
                } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { poll(left - 1) } }
            }
            log.afterInitialLayout(in: w) { poll(36) }
        }
        log.afterInitialLayout(in: w) { run(0) }
    }
}
#endif
