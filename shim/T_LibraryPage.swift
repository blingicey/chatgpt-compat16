#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// ChatGPT 342 geometry fixture. See gpt/LIBPAGE.md for the instructions,
// conditional branches and fixture inputs. No user data or app resources.
private enum LPKey: Int, CaseIterable, Identifiable {
    case suggested, favourites, images, all
    var id: Int { rawValue }
    var label: String { ["推荐", "收藏", "图像", "全部"][rawValue] }
}
private struct LPPage: Identifiable { let id: LPKey }
private enum LPMode: String, CaseIterable {
    case native, inset, shim, sized, flush
    var compat: Bool { self == .shim || self == .sized || self == .flush }
}
private final class LPModel: ObservableObject {
    @Published var tab = LPKey.suggested
    @Published var selecting = false
    @Published var editing = false
    @Published var path: [Int] = []
    var leaves = [AnyView]()
    var mounted = Set<Int>()
}

private struct LPMark: UIViewRepresentable {
    let name: String
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { v.accessibilityIdentifier = "lp." + name }
}
private extension View {
    func lp(_ name: String) -> some View { background(LPMark(name: name)) }
}
private struct LPTop: PreferenceKey {
    static let defaultValue: Anchor<CGPoint>? = nil
    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) {
        value = value ?? nextValue()
    }
}
private struct LPHeight: EnvironmentKey { static let defaultValue: CGFloat? = nil }
private extension EnvironmentValues {
    var lpHeight: CGFloat? {
        get { self[LPHeight.self] }
        set { self[LPHeight.self] = newValue }
    }
}

// aea1d60 -> b42a5c0 -> b430eba. 24 + 2*10 for the label, then 2*16
// for the strip. Use the same labels and Dynamic Type category in both runs.
private struct LPTabs: View {
    @ObservedObject var model: LPModel
    let mode: LPMode
    private var labels: some View {
        HStack(spacing: 8) {
            ForEach(LPKey.allCases) { key in
                Button { model.tab = key } label: {
                    Text(key.label).font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.85)
                        .frame(minHeight: 24)
                        .padding(.vertical, 10).padding(.horizontal, 16)
                        .foregroundColor(model.tab == key ? .primary : .secondary)
                        .background(Capsule().fill(Color.primary.opacity(model.tab == key ? 0.19 : 0)))
                        .lp("chip\(key.rawValue)")
                }
                .buttonStyle(.plain).id(key)
            }
        }
    }
    var body: some View {
        if mode.compat {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) { labels }
                    .scrollIndicators(.hidden, axes: [.horizontal, .vertical])
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: model.tab, initial: true) { _, key in proxy.scrollTo(key) }
            }
            .padding(.vertical, 16)
            .contentMargins(.horizontal, 16, for: CCContentMarginPlacement.scrollContent)
            .contentMargins(.bottom, 0, for: CCContentMarginPlacement.scrollContent)
        } else {
            ScrollView(.horizontal, showsIndicators: false) { labels.padding(.horizontal, 16) }
                .frame(height: 44).padding(.vertical, 16)
        }
    }
}

// ae5c51a / aea1dfa. The synthetic PDF artwork and labels have bounded
// intrinsic size. A marker measures the entire row, a second one the icon.
private struct LPFile: View {
    let index: Int
    let selecting: Bool
    var body: some View {
        HStack(spacing: 16) {
            if selecting {
                Image(systemName: index == 0 ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20)).foregroundColor(.blue)
                    .padding(2).lp("check\(index)")
            }
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.13))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.secondary.opacity(0.25)))
                    .overlay(Image(systemName: "doc.text").foregroundColor(.red))
                    .frame(width: 40, height: 40).lp("icon\(index)")
                VStack(alignment: .leading, spacing: 2) {
                    Text(["行程计划", "项目笔记", "会议摘要", "作品集"][index % 4] + " \(index + 1).pdf")
                        .font(.body).lineLimit(1)
                    Text("示例文件").font(.subheadline).foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
        .lp("row\(index)")
    }
}

private struct LPCard: View {
    let index: Int
    var body: some View {
        // aea2dbc, 342b1c8: ordinary-size horizontal presentation.
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                VStack(spacing: 0) {
                    Color.blue.opacity(0.08)
                        .overlay(Image(systemName: index % 2 == 0 ? "folder.fill" : "doc.richtext")
                            .font(.title).foregroundColor(.blue))
                        .clipped()
                    Color.secondary.opacity(0.18).frame(height: 1)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(["项目资料", "灵感笔记", "阅读清单", "参考资料"][index])
                            .font(.subheadline.weight(.medium)).lineLimit(1)
                        Text("\(index + 2) 个文件").font(.footnote).foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                }.padding(1)
            }
            .background(Color.secondary.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .lp("card\(index)")
    }
}

private struct LPShelf: View {
    let mode: LPMode
    @ScaledMetric(relativeTo: .body) private var cardWidth: CGFloat = 163
    private func columns(_ items: CCSubviewsCollection) -> [CCSubviewsCollectionSlice] {
        // One-row overview branch. Keep the real slice identity and the
        // original containerRelativeFrame closure, including its width cap.
        items.indices.map { items[$0..<($0 + 1)] }
    }
    var body: some View {
        if mode.compat {
            ScrollView(.horizontal) {
                Group(subviews: ForEach(0..<4, id: \.self) { LPCard(index: $0) }) { children in
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(columns(children), id: \.first?.id) { slice in
                            VStack(alignment: .leading, spacing: 16) { ForEach(slice) { $0 } }
                                .containerRelativeFrame(.horizontal) { size, _ in min(size, cardWidth) }
                                // Separate isolation run for JOB LAYOUT. Never
                                // force a width on the actual shim measurement.
                                .frame(width: (mode == .sized || mode == .flush) ? 163 : nil)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden, axes: [.horizontal, .vertical])
            .fixedSize(horizontal: false, vertical: true)
            .scrollClipDisabled()
            .contentMargins(.bottom, 0, for: CCContentMarginPlacement.scrollContent)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(0..<4, id: \.self) { LPCard(index: $0).frame(width: 163) }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct LPHeading: View {
    let title: String
    var grid = false
    var body: some View {
        Text(title).font(.body.weight(.medium)).padding(.vertical, grid ? 12 : 0)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 16)
    }
}
private struct LPMosaic: View {
    // Two columns of local media with known aspect ratios. No media loader.
    private func column(_ col: Int) -> some View {
        LazyVStack(spacing: 16) {
            ForEach(0..<10, id: \.self) { row in
                let n = row * 2 + col
                RoundedRectangle(cornerRadius: 18)
                    .fill([Color.indigo, .teal, .orange, .purple][n % 4].opacity(0.45))
                    .aspectRatio([1.0, 0.8, 0.75, 1.2][n % 4] as CGFloat, contentMode: .fit)
                    .overlay(Image(systemName: n % 3 == 0 ? "moon.stars.fill" : "mountain.2.fill")
                        .font(.largeTitle).foregroundColor(.white))
                    .lp("grid\(n)")
            }
        }.frame(maxWidth: .infinity)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: -2) {
            LPHeading(title: "最近的图像")
            HStack(alignment: .top, spacing: 16) { column(0); column(1) }
                .padding(.horizontal, 16)
        }
    }
}

private struct LPResults: View {
    let key: LPKey
    let mode: LPMode
    let selecting: Bool
    var body: some View {
        if key == .favourites {
            VStack(spacing: 16) {
                Image(systemName: "star").frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12)))
                VStack(spacing: 4) {
                    Text("暂无收藏").font(.headline)
                    Text("收藏的文件会显示在这里").font(.subheadline).foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
            .padding(.horizontal, 16).lp("empty")
        } else if key == .images {
            LPMosaic()
        } else {
            LazyVStack(alignment: .leading, spacing: 16) {
                if key == .suggested {
                    VStack(alignment: .leading, spacing: -2) {
                        LPHeading(title: "文件夹", grid: true)
                        LPShelf(mode: mode).padding(.horizontal, 16)
                    }
                }
                ForEach(0..<2, id: \.self) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        LPHeading(title: group == 0 ? "最近文件" : "更早").lp("section\(group)")
                        LazyVStack(spacing: 0) {
                            ForEach(0..<6, id: \.self) { row in
                                LPFile(index: group * 6 + row, selecting: selecting)
                            }
                        }
                    }
                }
            }
        }
    }
}

// ae57708 / ae52082. The placeholder lives inside the ScrollView and
// publishes an anchor only for the active tab. The control puts the strip
// directly in the scroll content and needs no preference or measured state.
private struct LPCollection: View {
    @Environment(\.lpHeight) private var header
    @ObservedObject var model: LPModel
    let key: LPKey
    let mode: LPMode
    let overlap: CGFloat
    var position: Binding<CCScrollPosition>?

    private func content(_ width: CGFloat, _ height: CGFloat) -> some View {
        VStack(spacing: 0) {
            if mode.compat {
                Color.clear.frame(height: header ?? 0)
                    .anchorPreference(key: LPTop.self, value: .top) { model.tab == key ? $0 : nil }
                    .accessibilityHidden(true)
            } else {
                LPTabs(model: model, mode: mode).lp("strip")
            }
            if model.leaves.isEmpty {
                LPResults(key: key, mode: mode, selecting: model.selecting)
            } else {
                LPRealContent(model: model, key: key)
            }
        }
        .frame(width: width)
        .frame(minHeight: max(0, height - overlap), alignment: .top)
        .lp("content\(key.rawValue)")
    }
    var body: some View {
        GeometryReader { g in
            if let position {
                ScrollView { content(g.size.width, g.size.height) }
                    .scrollPosition(position, anchor: nil)
                    .scrollDismissesKeyboard(.interactively)
                    .g16_scrollBounceBehavior(.always, axes: .vertical)
            } else {
                ScrollView {
                    content(g.size.width, g.size.height)
                        .padding(.bottom, overlap)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }
}

private struct LPCompat: View {
    @ObservedObject var model: LPModel
    let mode: LPMode
    let overlap: CGFloat
    @CCLazyState private var stripHeight: CGFloat = 0
    @CCLazyState private var positions: [LPKey: CCScrollPosition] = [:]

    private func position(_ key: LPKey) -> Binding<CCScrollPosition> {
        let map = $positions
        let top = CCScrollPosition(idType: Never.self, edge: .top)
        return Binding(get: { map.wrappedValue[key] ?? top }, set: { map.wrappedValue[key] = $0 })
    }
    private var tabs: some View {
        let pages = LPKey.allCases.map { LPPage(id: $0) }
        let rows = ccSpaceRows(pages) { page in
            CCTab(value: page.id) {
                LPCollection(model: model, key: page.id, mode: mode, overlap: overlap,
                             position: position(page.id))
                    .background(Color(uiColor: .systemBackground))
                    .toolbarVisibility(.hidden, for: .tabBar)
            }
        }
        return TabView(selection: $model.tab) {
            CCTabContentBuilder<LPKey>.Content(content: rows)
        }
        .tabViewStyle(CCTabBarOnlyTabViewStyle())
    }
    var body: some View {
        tabs
            .environment(\.lpHeight, stripHeight)
            .overlayPreferenceValue(LPTop.self) { anchor in
                GeometryReader { g in
                    let y = anchor.map { g[$0].y } ?? 0
                    LPTabs(model: model, mode: .shim)
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { stripHeight = $0 }
                        .lp("strip")
                        .offset(y: y)
                        .opacity(anchor == nil ? 0 : 1)
                        .allowsHitTesting(y + stripHeight > 0)
                        .accessibilityHidden(y + stripHeight <= 0)
                }.clipped().lp("clip")
            }
            .id(0)
            .contentMargins(.top, mode == .flush ? 0 : nil, for: CCContentMarginPlacement.scrollContent)
            .background(Color(uiColor: .systemBackground))
            // 9322dc8 returns zero before iOS 26. VersionedView takes
            // the safeAreaInset fallback at 9595e4c on iOS 16.
            .contentMargins(.bottom, 0, for: CCContentMarginPlacement.scrollContent)
            .contentMargins(.bottom, nil, for: CCContentMarginPlacement.scrollIndicators)
            .background(CCObsPumpView())
    }
}

private struct LPNative: View {
    @ObservedObject var model: LPModel
    let overlap: CGFloat
    var body: some View {
        TabView(selection: $model.tab) {
            ForEach(LPKey.allCases) { key in
                LPCollection(model: model, key: key, mode: .native, overlap: overlap)
                    .background(Color(uiColor: .systemBackground))
                    .toolbar(.hidden, for: .tabBar)
                    .tabItem { EmptyView() }.tag(key)
            }
        }
        .tabViewStyle(DefaultTabViewStyle())
    }
}

private struct LPField: View {
    @ObservedObject var model: LPModel
    let mode: LPMode
    @FocusState private var focused: Bool
    private var bar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("搜索", text: .constant("")).textFieldStyle(.plain)
                    .submitLabel(.search).disableAutocorrection(true)
                    .textInputAutocapitalization(.never).focused($focused)
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(Capsule().fill(Color(uiColor: .tertiarySystemFill))
                .background(Capsule().fill(Color(uiColor: .systemBackground))))
            .lp("search")
            if model.editing {
                Button { model.editing = false } label: {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.lp("cancel")
            }
        }
        .padding(.horizontal, model.editing ? 12 : 32)
        .padding(.bottom, 8)
        .frame(maxWidth: 768)
    }
    var body: some View {
        if mode.compat {
            bar.modifier(CC_GeometryGroupEffect())
                .onChange(of: model.editing, initial: true) { _, value in focused = value }
        } else {
            bar.onChange(of: model.editing) { focused = $0 }
        }
    }
}

private struct LPRoot: View {
    @ObservedObject var model: LPModel
    let mode: LPMode
    @ViewBuilder private var controls: some View {
        if model.selecting {
            Button("移到文件夹") {}.frame(maxWidth: .infinity).frame(height: 48)
                .background(.regularMaterial).lp("actions").padding(.bottom, 8)
        } else {
            LPField(model: model, mode: mode)
        }
    }
    var body: some View {
        NavigationStack(path: $model.path) {
            Group {
                if mode.compat {
                    LPCompat(model: model, mode: mode, overlap: 0)
                        .safeAreaInset(edge: .bottom, spacing: 0) { controls }
                } else if mode == .inset {
                    // System-only inset across the same iOS 16 TabView boundary.
                    LPNative(model: model, overlap: 0)
                        .safeAreaInset(edge: .bottom, spacing: 0) { controls }
                } else {
                    LPNative(model: model, overlap: 56)
                        .overlay(alignment: .bottom) { controls }
                }
            }
            .navigationTitle("资料空间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(uiColor: .systemBackground), for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 24) {
                        Button {} label: { Image(systemName: "plus") }
                        Button { model.selecting.toggle() } label: { Image(systemName: "ellipsis") }
                            .foregroundColor(.primary)
                    }
                }
            }
            .navigationDestination(for: Int.self) { _ in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<12, id: \.self) { i in LPFile(index: i, selecting: false) }
                    }.lp("folder")
                }
                .navigationTitle("文件夹")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .environment(\.sizeCategory, .large)
    }
}

private enum LPScene: String, CaseIterable {
    case suggested, scroll, images, back, all, end, reset, selection, empty, folder, pop, search
    var key: LPKey {
        switch self {
        case .images: return .images
        case .all, .end, .reset, .selection: return .all
        case .empty: return .favourites
        default: return .suggested
        }
    }
    var marks: [String] {
        if self == .folder { return ["title", "folder", "row0", "icon0"] }
        var names = ["title", self == .selection ? "actions" : "search", "bottom"]
        if self != .end { names += ["strip", "chip0", "chip1", "chip2", "chip3"] }
        switch self {
        case .images: names += ["grid0", "grid1", "grid2", "grid3"]
        case .empty: names += ["empty"]
        case .selection: names += ["row0", "check0", "icon0"]
        case .end: names += ["row11", "gap"]
        case .all, .reset: names += ["row0", "icon0", "section0", "section1"]
        case .search: names += ["cancel", "row0", "card0"]
        default: names += ["row0", "icon0", "card0", "card1", "card2", "section0"]
        }
        return names
    }
}

@MainActor private final class LPDriver {
    let log: CCRoundLog
    let w: UIWindow
    weak var previous: UIWindow?
    var model = LPModel()
    var mode = LPMode.native
    var dark = false
    var reference = [String: CGRect]()
    var initial = [String: CGRect]()
    var rows = "theme\tmode\tstate\tmark\tx\ty\twidth\theight\tdelta\n"
    let out = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cc_out")
    var theme: String { dark ? "dark" : "light" }
    init(_ log: CCRoundLog, _ window: UIWindow) {
        self.log = log
        w = window
        previous = window.windowScene?.windows.first { $0.isKeyWindow && $0 !== window }
    }
    func find<T: UIViewController>(_ vc: UIViewController?, _ type: T.Type) -> T? {
        if let match = vc as? T { return match }
        for child in vc?.children ?? [] {
            if let result = find(child, type) { return result }
        }
        return nil
    }
    var nav: UINavigationController? { find(w.rootViewController, UINavigationController.self) }
    var tabs: UITabBarController? { find(nav?.topViewController, UITabBarController.self) }
    func mark(_ id: String, _ v: UIView) -> UIView? {
        guard !v.isHidden, v === w || v.window === w else { return nil }
        if v.accessibilityIdentifier == "lp." + id { return v }
        if id == "title", let label = v as? UILabel, label.alpha > 0,
           label.text == (model.path.isEmpty ? "资料空间" : "文件夹") { return v }
        for child in v.subviews { if let hit = mark(id, child) { return hit } }
        return nil
    }
    func frame(_ name: String) -> CGRect? {
        let root: UIView?
        if name == "title" { root = nav?.navigationBar }
        else if !model.path.isEmpty { root = nav?.topViewController?.viewIfLoaded }
        else if ["clip", "strip", "search", "cancel", "actions"].contains(name) || name.hasPrefix("chip") {
            root = w
        } else { root = tabs?.selectedViewController?.viewIfLoaded }
        guard let root, let v = mark(name, root) else { return nil }
        return v.convert(v.bounds, to: w)
    }
    func scroll() -> UIScrollView? {
        guard let view = tabs?.selectedViewController?.viewIfLoaded else { return nil }
        var node = mark("content\(model.tab.rawValue)", view)
        while let v = node {
            if let s = v as? UIScrollView { return s }
            node = v.superview
        }
        return nil
    }
    func capture(_ id: String) -> Bool {
        // Only the standalone synthetic fixture window. Never the screen,
        // keyboard, app, or a window belonging to a real application.
        guard getenv("CC_TEST_HOST") != nil, Bundle.main.bundleIdentifier == "org.compat16.fixture" else { return false }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let image = UIGraphicsImageRenderer(bounds: w.bounds, format: format).image { _ in
            w.drawHierarchy(in: w.bounds, afterScreenUpdates: false)
        }
        guard let data = image.pngData() else { return false }
        do { try data.write(to: out.appendingPathComponent("libpage_\(id).png")); return true }
        catch { return false }
    }
    func record(_ scene: LPScene) {
        let id = "\(theme).\(mode.rawValue).\(scene.rawValue)"
        let field = CCRoundLog.find(UITextField.self, in: w)
        let s = scroll()
        let depth = nav?.viewControllers.count ?? -1
        let selected = tabs?.selectedIndex ?? -1
        let onPage = scene == .folder ? depth == 2 : depth == 1 && selected == scene.key.rawValue && s != nil
        var frames = [String: CGRect]()
        for name in scene.marks { frames[name] = frame(name) }
        if let search = frames[scene == .selection ? "actions" : "search"] {
            frames["bottom"] = CGRect(x: 0, y: search.minY, width: w.bounds.width, height: w.bounds.height - search.minY)
            if let last = frames["row11"] {
                frames["gap"] = CGRect(x: 0, y: last.maxY, width: 0, height: search.minY - last.maxY)
            }
        }
        // The offset chip can be partly above the clipped overlay. Record
        // its visible portion below the navigation bar as a separate check.
        var names = scene.marks
        if let chip = frames["chip0"], let bar = nav?.navigationBar {
            let barY = bar.convert(bar.bounds, to: w).maxY
            let top = max(barY, mode.compat ? frame("clip")?.minY ?? .infinity : barY)
            names.append("visibleChip")
            if top.isFinite {
                let start = max(top, chip.minY)
                frames["visibleChip"] = CGRect(x: chip.minX, y: start, width: chip.width,
                                               height: max(0, chip.maxY - start))
            }
        }
        let missing = names.filter { frames[$0] == nil }
        let focus = field?.isFirstResponder == true
        log.check(onPage && missing.isEmpty && (scene != .search || focus), id + ".mounted",
                  "all window frames", "depth=\(depth) index=\(selected) focus=\(focus) missing=\(missing.joined(separator: ","))")
        var maxDelta: CGFloat = 0
        var worst = ""
        for name in names {
            guard let r = frames[name] else { continue }
            let k = scene.rawValue + "." + name
            if mode == .native { reference[k] = r }
            let d = reference[k].map { delta(r, $0) } ?? -1
            if d > maxDelta || d < 0 { maxDelta = d < 0 ? 9999 : d; worst = name }
            let values = [r.origin.x, r.origin.y, r.size.width, r.size.height, d]
            rows += "\(theme)\t\(mode.rawValue)\t\(scene.rawValue)\t\(name)\t" +
                values.map { String(format: "%.3f", Double($0)) }.joined(separator: "\t") + "\n"
        }
        if mode != .native {
            log.check(maxDelta <= 1 && missing.isEmpty, id + ".frames", "within 1pt", "max=\(maxDelta) mark=\(worst)")
        }
        if scene == .suggested {
            initial = frames
            let chip = frames["chip0"] ?? .zero, strip = frames["strip"] ?? .zero
            let row = frames["row0"] ?? .zero, card = frames["card0"] ?? .zero
            let bottom = frames["bottom"]?.height ?? -1
            let ok = abs(chip.minX - 16) <= 1 && abs(chip.height - 44) <= 1 && abs(strip.height - 76) <= 1
                && abs(chip.minY - strip.minY - 16) <= 1 && abs(card.minX - 16) <= 1
                && row.minY > card.maxY && row.maxY < w.bounds.midY + 90 && abs(bottom - 90) <= 1
            log.check(ok, id + ".geometry", "compact header and visible first file",
                      "chip=\(chip) strip=\(strip) card=\(card) row=\(row) bottom=\(bottom)")
        }
        if scene == .scroll || scene == .back {
            let visible = frames["visibleChip"]?.height ?? -1
            // 44 - (36 - 16) = 24 pt still below the navigation bar.
            log.check(abs(visible - 24) <= 1, id + ".clip", "24pt below bar", "visible=\(visible)")
            let dy = ["strip", "row0", "card0"].map { (initial[$0]?.minY ?? -999) - (frames[$0]?.minY ?? 999) }
            log.check(dy.allSatisfy { abs($0 - 36) <= 1 }, id + ".position", "36pt, no replay on return", "dy=\(dy)")
        }
        if scene == .end {
            let y = frames["row11"]?.maxY ?? -1, top = frames["search"]?.minY ?? -1
            log.check(y > 0 && abs(top - y) <= 1, id + ".clearance", "last row clears search",
                      "last=\(y) search=\(top) inset=\(s?.adjustedContentInset.bottom ?? -1) scroll=\(s?.frame ?? .zero) size=\(s?.contentSize ?? .zero)")
        }
        if scene == .images {
            let a = frames["grid0"] ?? .zero, b = frames["grid1"] ?? .zero
            log.check(abs(a.minX - 16) <= 1 && abs(b.minX - a.maxX - 16) <= 1 && abs(b.maxX - 398) <= 1,
                      id + ".columns", "16pt edges and gutter", "first=\(a) next=\(b)")
        }
        log.check(capture(id), id + ".png", "synthetic PNG", "window=\(w.bounds.size)")
        try? rows.write(to: out.appendingPathComponent("libpage.tsv"), atomically: true, encoding: .utf8)
    }
    func delta(_ a: CGRect, _ b: CGRect) -> CGFloat {
        max(abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.width - b.width), abs(a.height - b.height))
    }
    func start(_ round: Int = 0) {
        guard !w.isHidden else { return }
        let rounds = 2 * LPMode.allCases.count
        guard round < rounds, let host = w.rootViewController as? UIHostingController<AnyView> else {
            log.check(round == rounds && rows.count > 0, "rounds", "\(rounds)", "\(round)")
            previous?.makeKey()
            log.done()
            return
        }
        w.makeKey()
        dark = round >= LPMode.allCases.count
        mode = LPMode.allCases[round % LPMode.allCases.count]
        if mode == .native { reference.removeAll() }
        w.overrideUserInterfaceStyle = dark ? .dark : .light
        model = LPModel()
        let home = w.safeAreaInsets.bottom
        log.check(w.bounds.size == CGSize(width: 414, height: 896) && home == 34,
                  "\(theme).\(mode.rawValue).window", "414x896 home=34", "size=\(w.bounds.size) safe=\(w.safeAreaInsets)")
        host.rootView = AnyView(LPRoot(model: model, mode: mode).id(round))
        run(0, round)
    }
    // A first responder may already exist while the keyboard is still
    // animating. Wait for three stationary samples, without targeting a y.
    func settleSearch(_ remaining: Int, _ old: CGRect? = nil, _ stable: Int = 0,
                      then next: @escaping @MainActor () -> Void) {
        guard !w.isHidden else { return }
        let r = frame("search")
        let field = CCRoundLog.find(UITextField.self, in: w)
        let still = field?.isFirstResponder == true && r != nil && old == r
        let count = still ? stable + 1 : 0
        if count >= 2 || remaining == 0 {
            log.check(count >= 2, theme + "." + mode.rawValue + ".search.settled",
                      "stationary focused field", "stable=\(count)")
            next()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            self.settleSearch(remaining - 1, r, count, then: next)
        }
    }
    func run(_ index: Int, _ round: Int) {
        guard !w.isHidden else { return }
        let steps = mode == .inset ? [LPScene.suggested, .all, .end, .empty] :
            (mode == .flush ? [.suggested, .scroll, .images, .back] : LPScene.allCases)
        guard index < steps.count else {
            model.editing = false
            w.endEditing(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { self.start(round + 1) }
            return
        }
        let step = steps[index]
        switch step {
        case .scroll, .end, .reset:
            if let s = scroll() {
                let y = step == .end ? s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom :
                    (step == .scroll ? 36 : 0) - s.adjustedContentInset.top
                // A UIKit offset write by itself is not a drag. Notify
                // the position binding through the same pan-begin callbacks.
                if mode.compat { ccBeginScrollTest(w, s) }
                s.setContentOffset(CGPoint(x: s.contentOffset.x, y: y), animated: false)
            }
        case .selection: model.selecting = true
        case .folder: model.tab = step.key; model.path = [1]
        case .pop: model.path = []
        case .search: model.editing = true
        default: model.selecting = false; model.tab = step.key
        }
        let delay = [LPScene.suggested, .folder, .pop, .search].contains(step) ? 1.1 : 0.5
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            self.log.afterInitialLayout(in: self.w) {
                let next = {
                    self.record(step)
                    self.run(index + 1, round)
                }
                if step == .search { self.settleSearch(12, then: next) }
                else { next() }
            }
        }
    }
}

@MainActor @_cdecl("cc_selftest_libpage")
public func cc_selftest_libpage() {
    let log = CCRoundLog("libpage", afterHost: true, timeout: 135)
    guard getenv("CC_TEST_HOST") != nil, Bundle.main.bundleIdentifier == "org.compat16.fixture" else {
        log.check(false, "host", "standalone simulator only", "wrong host")
        log.done()
        return
    }
    _ = log.host(EmptyView(), staged: true) { w in
        log.afterInitialLayout(in: w) { LPDriver(log, w).start() }
    }
}

// Unlike the PNG host this runs inside the offline 342 simulator process.
// The existing whitelist and full field checks are shared with spacepath.
private struct LPRealContent: View {
    let model: LPModel
    let key: LPKey
    private func leaf(_ i: Int, _ height: CGFloat) -> some View {
        model.leaves[i].frame(height: height).clipped().lp("leaf\(i)")
            .onAppear { model.mounted.insert(i) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch key {
            case .suggested:
                HStack(spacing: 16) {
                    leaf(2, 136).frame(width: 163)
                    leaf(7, 136).frame(width: 163)
                }
                HStack(spacing: 16) {
                    leaf(4, 40).frame(width: 40)
                    Text("Fixture.pdf")
                }.padding(.vertical, 12)
            case .favourites:
                leaf(0, 140)
                leaf(1, 140)
            case .images:
                leaf(3, 140)
                leaf(8, 120).frame(width: 163)
            case .all:
                HStack(spacing: 16) { leaf(5, 44); leaf(6, 44) }
            }
        }.padding(.horizontal, 16)
    }
}

@MainActor @_cdecl("cc_selftest_libpageapp")
public func cc_selftest_libpageapp() {
    let log = CCRoundLog("libpageapp", afterHost: true, timeout: 40)
    guard getenv("CC_SIM_OFFLINE") != nil, getenv("CC_TEST_HOST") == nil else {
        log.check(false, "process", "offline 342", "not available")
        log.done()
        return
    }
    let p = LPModel()
    p.leaves = ccSpaceAppLeaves(log)
    guard p.leaves.count == 9 else {
        log.check(false, "leaves", "nine verified instances", "count=\(p.leaves.count)")
        log.done()
        return
    }
    _ = log.host(LPRoot(model: p, mode: .shim), staged: true) { w in
        let probe = LPDriver(log, w)
        probe.model = p
        let ids = [[2,7,4], [0,1], [3,8], [5,6]]
        @MainActor func run(_ i: Int) {
            guard !w.isHidden else { return }
            guard i < ids.count else {
                log.check(p.mounted.count == 9, "mounted", "nine appearances", "count=\(p.mounted.count)")
                log.done()
                return
            }
            p.tab = LPKey.allCases[i]
            @MainActor func poll(_ left: Int) {
                guard !w.isHidden else { return }
                let visible = ids[i].filter { id in
                    guard p.mounted.contains(id), let r = probe.frame("leaf\(id)") else { return false }
                    return !r.intersection(w.bounds).isEmpty
                }
                let ok = probe.tabs?.selectedIndex == i && visible.count == ids[i].count
                let strip = probe.frame("strip") ?? .zero
                let chip = probe.frame("chip0") ?? .zero
                let search = probe.frame("search") ?? .zero
                let top = probe.frame("leaf\(ids[i][0])")?.minY ?? -1
                let aligned = abs(strip.height - 76) <= 1 && abs(chip.height - 44) <= 1 &&
                    abs(chip.minX - 16) <= 1 && abs(chip.minY - strip.minY - 16) <= 1 &&
                    abs(search.height - 48) <= 1 && abs(search.minX - 32) <= 1 &&
                    abs(w.bounds.maxY - w.safeAreaInsets.bottom - 8 - search.maxY) <= 1 &&
                    top >= strip.maxY - 1 && top < search.minY
                if (ok && aligned) || left == 0 {
                    log.check(ok, "page\(i)", "selected with leaves on screen", "count=\(visible.count)")
                    log.check(aligned, "bounds\(i)", "leaf between compact strip and search",
                              "strip=\(strip) chip=\(chip) top=\(top) search=\(search)")
                    run(i + 1)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { poll(left - 1) }
                }
            }
            log.afterInitialLayout(in: w) { poll(40) }
        }
        log.afterInitialLayout(in: w) { run(0) }
    }
}
#endif
