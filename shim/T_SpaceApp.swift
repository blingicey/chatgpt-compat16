#if targetEnvironment(simulator)
import SwiftUI
import UIKit

@_silgen_name("cc_space_type")
private func spaceMetadata(_ address: UInt32) -> UnsafeRawPointer?

private func spaceType(_ address: UInt32) -> Any.Type? {
    guard let pointer = spaceMetadata(address) else { return nil }
    return unsafeBitCast(pointer, to: Any.Type.self)
}

// No object constructors or guessed enum discriminators. Check every field,
// including nested generic arguments and offsets, before making a value.
private func spaceCopy<Local, Real>(_ value: Local, as type: Real.Type) -> Real? {
    let a = ccObservedFields(Local.self), b = ccObservedFields(type)
    guard !a.isEmpty, a.count == b.count,
          a.indices.allSatisfy({ a[$0].0 == b[$0].0 && a[$0].1 == b[$0].1 && a[$0].2 == b[$0].2 }),
          MemoryLayout<Local>.size == MemoryLayout<Real>.size,
          MemoryLayout<Local>.stride == MemoryLayout<Real>.stride,
          MemoryLayout<Local>.alignment == MemoryLayout<Real>.alignment else { return nil }
    return unsafeBitCast(value, to: Real.self)
}

private struct LayoutKey<L: Hashable>: Hashable { let value: L }
private struct NoProvider<T>: Hashable {}
private extension EnvironmentValues {
    subscript<L: Hashable>(local key: LayoutKey<L>) -> L { key.value }
    subscript<T>(absent key: NoProvider<T>) -> T? { nil }
}

private struct Loading<L> { let _contentLayout: Environment<L> }
private struct UploadIcon { let name: String }
private struct FilterControl { let count: Int; let onOpen: () -> Void }
private struct CardLayout {
    let minimumHeight: CGFloat
    let aspectRatio: CGFloat?
    let isPhotoGrid: Bool
}
private struct Cover<ID, Provider, Entry> {
    let id: ID
    let _previews: Environment<Provider?>
    let __entry: CCLazyState<Entry?>
}
private struct Handler<Action> {
    let _handle: (Action) -> Void
    let _identity: ObjectIdentifier?
}
private struct GridFields<Item, H> {
    let items: [Item]
    let isLoadingMore: Bool
    let actionHandler: H
}

@MainActor func ccSpaceAppLeaves(_ log: CCRoundLog, baseline: Bool = false) -> [AnyView] {
    func checked<T, V: View>(_ value: T, _ real: V.Type) -> AnyView? {
        guard let view = spaceCopy(value, as: real) else { return nil }
        return AnyView(view)
    }
    func loading<L: CaseIterable & Hashable>(_ layout: L.Type) -> [AnyView] {
        guard let type = spaceType(0xae5be30) as? any View.Type else { return [] }
        return L.allCases.compactMap { value in
            let key = LayoutKey(value: value)
            return checked(Loading(_contentLayout: Environment(\EnvironmentValues.[local: key])), type)
        }
    }
    func cover<ID: RawRepresentable>(_ tag: ID.Type) -> AnyView? {
        guard let raw = "fixture" as? ID.RawValue, let id = ID(rawValue: raw),
              let provider = spaceType(0xae50f40), let entry = spaceType(0xae50f96),
              let type = spaceType(0xae62868) as? any View.Type else { return nil }
        func withProvider<P>(_ p: P.Type) -> AnyView? {
            func withEntry<E>(_ e: E.Type) -> AnyView? {
                let value = Cover<ID, P, E>(id: id, _previews: Environment(\EnvironmentValues.[absent: NoProvider<P>()]),
                                             __entry: CCLazyState(wrappedValue: nil))
                return checked(value, type)
            }
            return _openExistential(entry, do: withEntry)
        }
        return _openExistential(provider, do: withProvider)
    }
    func grid<A>(_ action: A.Type) -> AnyView? {
        guard let item = spaceType(0xae5194a), let handler = spaceType(0xae57682),
              let type = spaceType(0xae5767c) as? any View.Type else { return nil }
        func withHandler<H>(_ h: H.Type) -> AnyView? {
            guard let local = spaceCopy(Handler<A>(_handle: { _ in }, _identity: nil), as: h) else { return nil }
            func withItem<I>(_ i: I.Type) -> AnyView? {
                checked(GridFields<I, H>(items: [], isLoadingMore: false, actionHandler: local), type)
            }
            return _openExistential(item, do: withItem)
        }
        return _openExistential(handler, do: withHandler)
    }

    // ImageCardMedia uses a _LayoutRoot<NaturalMediaLayout> with one
    // media child. Exercise the real layout witness with a local child.
    func media<L: Layout>(_ type: L.Type, grid: Bool) -> AnyView? {
        let fields = CardLayout(minimumHeight: 56, aspectRatio: grid ? 1 : nil, isPhotoGrid: grid)
        guard let layout = spaceCopy(fields, as: type) else { return nil }
        return AnyView(layout { Color.gray.frame(minHeight: 56, maxHeight: 120) })
    }
    var leaves = [AnyView]()
    if let layout = spaceType(0xae5114e) as? any (CaseIterable & Hashable).Type { leaves = loading(layout) }
    log.check(leaves.count == 2, "loading", "both real layout cases", "count=\(leaves.count)")
    func add(_ view: AnyView?, _ name: String) {
        log.check(view != nil, name, "verified concrete view", "constructed=\(view != nil)")
        if let view { leaves.append(view) }
    }
    if let tag = spaceType(0xaaca6d8) as? any RawRepresentable.Type { add(cover(tag), "cover") }
    else { add(nil, "cover") }
    if let action = spaceType(0xae522e0) { add(_openExistential(action, do: grid), "grid") }
    else { add(nil, "grid") }
    if let type = spaceType(0xae64800) as? any View.Type { add(checked(UploadIcon(name: "fixture.pdf"), type), "icon") }
    else { add(nil, "icon") }
    if baseline { return leaves }
    if let type = spaceType(0xaea1f90) as? any View.Type {
        add(checked(FilterControl(count: 0, onOpen: {}), type), "filter.empty")
        add(checked(FilterControl(count: 2, onOpen: {}), type), "filter.active")
    } else { add(nil, "filter") }
    if let type = spaceType(0xaea4828) as? any Layout.Type {
        add(media(type, grid: false), "layout.card")
        add(media(type, grid: true), "layout.photo")
    } else { add(nil, "layout") }
    return leaves
}

private struct NativePage<K: Hashable, V: View>: Identifiable { let id: K; let content: V }
private final class NativeProbe<K: Hashable>: ObservableObject {
    @Published var tab: K
    @Published var generation = 0
    let keys: [K]
    var map: Binding<[K: CCScrollPosition]>?
    var shown: K?
    var mounted = Set<Int>()
    init(_ keys: [K], _ first: K) { self.keys = keys; tab = first }
}

private struct NativeSpace<K: Hashable>: View {
    @ObservedObject var probe: NativeProbe<K>
    let leaves: [AnyView]
    @CCLazyState private var positions: [K: CCScrollPosition] = [:]
    init(probe: NativeProbe<K>, leaves: [AnyView]) {
        self.probe = probe
        self.leaves = leaves
        // Cover the inline Storage.value path as well as the ordinary
        // .initially constructor exercised by the standalone space16 host.
        _positions.storage = .value([:])
    }
    var body: some View {
        let map = $positions
        let pages = probe.keys.map { key in
            let initial = CCScrollPosition(idType: Never.self, edge: .top)
            let position = Binding(get: { map.wrappedValue[key] ?? initial },
                                   set: { map.wrappedValue[key] = $0 })
            let content = ScrollView {
                VStack {
                    ForEach(leaves.indices, id: \.self) { index in
                        leaves[index].frame(height: 140).clipped().onAppear { probe.mounted.insert(index) }
                    }
                    Color.clear.frame(height: 980)
                }
            }
            .scrollPosition(position, anchor: .top)
            .onAppear { probe.shown = key }
            return NativePage(id: key, content: content)
        }
        let back: AnyView? = AnyView(Color.white)
        let rows = ccSpaceRows(pages) { page in
            CCTab(value: page.id) {
                page.content.background(Color.white)
                    .toolbarVisibility(.hidden, for: .tabBar)
                    .background { back }
            }
        }
        // A prebuilt closure calls the shim's TabContent overload and
        // preserves the concrete ForEach type through the result builder.
        let content = { rows }
        return TabView(selection: $probe.tab, content: content)
        .tabViewStyle(CCTabBarOnlyTabViewStyle())
        .id(probe.generation)
        .onAppear { probe.map = map }
        .background(CCObsPumpView())
    }
}

@MainActor @_cdecl("cc_selftest_spaceapp")
public func cc_selftest_spaceapp() {
    let log = CCRoundLog("spaceapp", afterHost: true, timeout: 40)
    guard let tab = spaceType(0xae5144a) as? any (CaseIterable & Hashable).Type,
          let detail = spaceType(0xae50f12) as? any Hashable.Type else {
        log.check(false, "types", "342 in offline simulator", "unavailable")
        log.done()
        return
    }
    func verify<K: Hashable>(_ type: K.Type, _ address: UInt32, _ storage: UInt32, _ name: String) {
        let nested = spaceType(storage) == CCLazyState<[K: CCScrollPosition]>.Storage.self
        log.check(nested, name + ".storage", "resolved storage", "matches=\(nested)")
        let ok = spaceType(address) == CCLazyState<[K: CCScrollPosition]>.self
        log.check(ok && MemoryLayout<K>.size == 1, name, "resolved dictionary wrapper", "matches=\(ok) size=\(MemoryLayout<K>.size)")
    }
    verify(tab, 0xae5ba72, 0xae5ba5a, "space.map")
    verify(detail, 0xae517ac, 0xae51794, "detail.map")
    exerciseSpaceTabs(tab, ccSpaceAppLeaves(log), log)
}

private enum HostTab: Hashable, CaseIterable { case suggested, favorites, images, all }

@MainActor @_cdecl("cc_selftest_spaceremount")
public func cc_selftest_spaceremount() {
    let log = CCRoundLog("spaceremount", afterHost: true, timeout: 40)
    exerciseSpaceTabs(HostTab.self, Array(repeating: AnyView(Color.gray), count: 9), log)
}

// iOS 16 TabView control for changing .id and selection in the same
// transaction. System rows, tags and style, without any CC modifiers.
private struct ControlSpace<K: Hashable>: View {
    @ObservedObject var probe: NativeProbe<K>
    let leaves: [AnyView]
    var body: some View {
        let back: AnyView? = AnyView(Color.white)
        return TabView(selection: $probe.tab) {
            ForEach(probe.keys, id: \.self) { key in
                ScrollView {
                    VStack {
                        ForEach(leaves.indices, id: \.self) { index in
                            leaves[index].frame(height: 140).clipped().onAppear { probe.mounted.insert(index) }
                        }
                        Color.clear.frame(height: 980)
                    }
                }
                .onAppear { probe.shown = key }
                .background(Color.white)
                .toolbar(.hidden, for: .tabBar)
                .background { back }
                .tabItem { EmptyView() }.tag(key)
            }
        }
        .tabViewStyle(DefaultTabViewStyle())
        .id(probe.generation)
    }
}

private struct RemountSelection: Equatable {
    let model, page, selected: Int
    @MainActor static var system: [Int: Self] = [:]
}

@MainActor @_cdecl("cc_selftest_spacecontrol")
public func cc_selftest_spacecontrol() {
    let log = CCRoundLog("spacecontrol", afterHost: true, timeout: 40)
    let leaves = Array(repeating: AnyView(Color.gray), count: 9)
    if let tab = spaceType(0xae5144a) as? any (CaseIterable & Hashable).Type {
        exerciseSpaceTabs(tab, leaves, log, control: true)
    } else {
        exerciseSpaceTabs(HostTab.self, leaves, log, control: true)
    }
}

// CGF ae57f66 -> ae5c64c. Unlike the standalone TabView control,
// SpaceScreen owns a path, route destination and toolbar. The page
// container is below the navigation title and overlay.
private struct NativeSpaceScreen<K: Hashable>: View {
    struct Folder: Hashable { let id: Int }
    @ObservedObject var probe: NativeProbe<K>
    let leaves: [AnyView]
    @CCLazyState private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            NativeSpace(probe: probe, leaves: leaves)
                .overlay(alignment: .top) { Color.clear.frame(height: 44).allowsHitTesting(false) }
                .navigationTitle("Space")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: Folder.self) { _ in Color.gray }
                .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("New") {} } }
        }
        .background(CCObsPumpView())
    }
}

@MainActor @_cdecl("cc_selftest_spacepath")
public func cc_selftest_spacepath() {
    let log = CCRoundLog("spacepath", afterHost: true, timeout: 40)
    if let tab = spaceType(0xae5144a) as? any (CaseIterable & Hashable).Type {
        exerciseSpaceTabs(tab, ccSpaceAppLeaves(log), log, path: true)
    } else {
        exerciseSpaceTabs(HostTab.self, Array(repeating: AnyView(Color.gray), count: 9), log, path: true)
    }
}

@MainActor private func exerciseSpaceTabs<K: Hashable & CaseIterable>(_ type: K.Type, _ views: [AnyView], _ log: CCRoundLog, baseline: Bool = false, control: Bool = false, path: Bool = false) {
    let keys = Array(K.allCases)
    guard keys.count == 4, Set(keys).count == 4, let first = keys.first else {
        log.check(false, "keys", "four distinct cases", "count=\(keys.count)")
        log.done()
        return
    }
    let p = NativeProbe(keys, first)
    let expected = baseline ? 5 : 9
    let root: AnyView
    if control { root = AnyView(NavigationStack { ControlSpace(probe: p, leaves: views) }) }
    else if path { root = AnyView(NativeSpaceScreen(probe: p, leaves: views)) }
    else if baseline { root = AnyView(NavigationStack { BaselineSpace(probe: p, leaves: views) }) }
    else { root = AnyView(NavigationStack { NativeSpace(probe: p, leaves: views) }) }
    _ = log.host(root, staged: true) { w in
        @MainActor func drive(_ i: Int) {
            guard i <= keys.count + 2 else {
                log.check(p.mounted.count == expected && (control || p.map?.wrappedValue.count == 4), "mount", "\(expected) leaves and expected key count",
                          "mounted=\(p.mounted.count) keys=\(p.map?.wrappedValue.count ?? -1)")
                p.map = nil
                log.done()
                return
            }
            // 0,1,2,3 then replace and request 0. After the comparison,
            // require two ordinary switches back to 1 and then 0, with
            // the existing saved positions and no new scroll requests.
            let index = i < keys.count ? i : (i == keys.count + 1 ? 1 : 0)
            let key = keys[index], y = CGFloat(90 + 30 * index)
            if i < keys.count && !control { p.map?.wrappedValue[key] = CCScrollPosition(idType: Never.self, x: 0, y: y) }
            if i == keys.count { p.generation += 1; p.shown = nil }
            p.tab = key
            var firstY: CGFloat?
            @MainActor func poll(_ n: Int) {
                guard !w.isHidden else { return }
                @MainActor func tabs(_ vc: UIViewController?) -> UITabBarController? {
                    if let t = vc as? UITabBarController { return t }
                    for child in vc?.children ?? [] { if let t = tabs(child) { return t } }
                    return nil
                }
                let bar = tabs(w.rootViewController)
                let selected = bar?.selectedIndex ?? -1
                let s = CCRoundLog.find(CCScrollProbeView.self, in: w)?.hook.scrollView
                let current = (bar?.selectedViewController?.viewIfLoaded).flatMap {
                    CCRoundLog.find(CCScrollProbeView.self, in: $0)?.hook.scrollView
                }
                let actual = s?.contentOffset.y ?? -1
                if firstY == nil { firstY = actual }
                let stored = p.map?.wrappedValue[key]?.point?.y ?? -1
                let targetShown = p.shown == key && selected == index && p.tab == key
                let ok = targetShown && (control || (stored == y && abs(actual - y) < 3))
                if ok || n == 0 {
                    let observed = RemountSelection(model: keys.firstIndex(of: p.tab) ?? -1,
                                                    page: p.shown.flatMap { keys.firstIndex(of: $0) } ?? -1,
                                                    selected: selected)
                    let details = "shown=\(p.shown == key) selected=\(selected) model=\(observed.model) page=\(observed.page) stored=\(stored) y=\(actual) first=\(firstY ?? -1) active=\(current?.contentOffset.y ?? -1) inset=\(s?.adjustedContentInset.top ?? -1) height=\(s?.contentSize.height ?? -1)"
                    if i >= keys.count && control {
                        // In the standalone iOS 16.4 stack the old tab
                        // can remain selected without a new onAppear.
                        // Capture all three outcomes for the parity test.
                        RemountSelection.system[i] = observed
                        let retained = selected == keys.count - 1 && observed.page == -1
                        log.check(observed.model == index && (targetShown || retained),
                                  "system.tab\(i)", "observed system selection", details)
                    } else if i >= keys.count && !path, let reference = RemountSelection.system[i] {
                        let visible = keys.indices.contains(selected) ? p.map?.wrappedValue[keys[selected]]?.point?.y : nil
                        let wanted = CGFloat(90 + 30 * selected)
                        log.check(reference == observed && stored == y && visible == wanted && abs(actual - wanted) < 3,
                                  "match.tab\(i)", "native selection and visible offset", details)
                    } else {
                        // The path-bound screen must actually switch,
                        // including both follow-up requests with no writes.
                        log.check(ok, "real.tab\(i)", "key and offset", details)
                    }
                    drive(i + 1)
                } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { poll(n - 1) } }
            }
            log.afterInitialLayout(in: w) { poll(40) }
        }
        log.afterInitialLayout(in: w) { drive(0) }
    }
}
// Keep the five-view failure from 52121290640 reproducible. This arm uses
// the original TabContent wrapper and .initially storage, with the same
// binding and simultaneous return-to-first-page + identity replacement.
private struct BaselinePage<K: Hashable>: Identifiable { let id: K }
private struct BaselineSpace<K: Hashable>: View {
    @ObservedObject var probe: NativeProbe<K>
    let leaves: [AnyView]
    @CCLazyState private var positions: [K: CCScrollPosition] = [:]
    var body: some View {
        let map = $positions
        let rows = ccSpaceRows(probe.keys.map { BaselinePage(id: $0) }) { page in
            let key = page.id
            let initial = CCScrollPosition(idType: Never.self, edge: .top)
            let position = Binding(get: { map.wrappedValue[key] ?? initial },
                                   set: { map.wrappedValue[key] = $0 })
            return CCTab(value: key) {
                ScrollView {
                    VStack {
                        ForEach(leaves.indices, id: \.self) { index in
                            leaves[index].frame(height: 140).clipped().onAppear { probe.mounted.insert(index) }
                        }
                        Color.clear.frame(height: 980)
                    }
                }
                .scrollPosition(position, anchor: .top)
                .onAppear { probe.shown = key }
                .toolbarVisibility(.hidden, for: .tabBar)
            }
        }
        return TabView(selection: $probe.tab) {
            CCTabContentBuilder<K>.Content(content: rows)
        }
        .tabViewStyle(CCTabBarOnlyTabViewStyle())
        .id(probe.generation)
        .onAppear { probe.map = map }
        .background(CCObsPumpView())
    }
}

@MainActor @_cdecl("cc_selftest_spacebase")
public func cc_selftest_spacebase() {
    let log = CCRoundLog("spacebase", afterHost: true, timeout: 40)
    guard let tab = spaceType(0xae5144a) as? any (CaseIterable & Hashable).Type else {
        log.check(false, "types", "342 in offline simulator", "unavailable")
        log.done()
        return
    }
    exerciseSpaceTabs(tab, ccSpaceAppLeaves(log, baseline: true), log, baseline: true)
}
#endif
