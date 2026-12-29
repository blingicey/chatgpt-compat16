#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// contentMargins and safeAreaPadding may inset what they are given. They must not make it larger in the other axis:
// the Library's tab row is a horizontal ScrollView of fixed height inside a GeometryReader, and its measured height
// pushes the file list down.
private struct MarginMark: UIViewRepresentable {
    let name: String
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { v.accessibilityIdentifier = "margins." + name }
}

private extension View {
    func mark(_ name: String) -> some View { background(MarginMark(name: name)) }
}

@MainActor private func marked(_ name: String, in view: UIView) -> UIView? {
    if view.accessibilityIdentifier == "margins." + name, view.window != nil { return view }
    for child in view.subviews { if let v = marked(name, in: child) { return v } }
    return nil
}

private struct MarginChips: View {
    let name: String
    var count = 4
    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { n in
                Text("Chip \(n)").frame(width: 80, height: 48).background(Capsule().fill(Color.gray.opacity(0.4)))
                    .mark("\(name).chip\(n)")
            }
        }
    }
}

// ChatGPTSpacesUI.Tabs (aea1d60): ScrollViewReader > ScrollView > scrollIndicators > fixedSize.
private struct MarginTabs: View {
    let name: String
    var count = 4
    var body: some View {
        ScrollViewReader { _ in
            ScrollView(.horizontal) { MarginChips(name: name, count: count) }
                .scrollIndicators(.hidden, axes: .horizontal)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct HeaderTop: PreferenceKey {
    static var defaultValue: Anchor<CGPoint>? { nil }
    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) { value = value ?? nextValue() }
}

private enum MarginRoom { case margin, native }
private struct MarginPage: Identifiable { let id: Int }

// ChatGPTSpacesUI.TabContainer (aea1fc2, body 343b000...343d4a8) with its values: the row is an overlay, positioned by
// an anchor that the page's own header publishes, and the header is as tall as the row was measured. The floating
// search bar outside (b430804, 9322938...93229e0) makes room for itself with contentMargins(.bottom).
private struct MarginLibrary: View {
    @State private var tab = 0
    @State private var stripHeight: CGFloat = 0
    let room: MarginRoom
    let report: (CGFloat) -> Void
    private func page(_ page: Int) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: stripHeight).anchorPreference(key: HeaderTop.self, value: .top) { page == 0 ? $0 : nil }
                VStack(spacing: 0) {
                    ForEach(0..<20, id: \.self) { n in
                        Text("File \(n)").frame(maxWidth: .infinity, alignment: .leading).frame(height: 60)
                            .mark("page\(page).row\(n)")
                    }
                }
            }
        }
    }
    private var tabs: some View {
        TabView(selection: $tab) {
            CCTabContentBuilder<Int>.Content(content: ccSpaceRows((0..<4).map { MarginPage(id: $0) }) { p in
                CCTab(value: p.id) {
                    page(p.id).background(Color(white: 0.95)).toolbarVisibility(.hidden, for: .tabBar).background { AnyView?.none }
                }
            })
        }
        .tabViewStyle(CCTabBarOnlyTabViewStyle())
        .overlayPreferenceValue(HeaderTop.self) { top in
            GeometryReader { p in
                MarginTabs(name: "library")
                    .padding(.vertical, 16)
                    .contentMargins(.horizontal, 16, for: CCContentMarginPlacement.scrollContent)
                    .contentMargins(.bottom, 0, for: CCContentMarginPlacement.scrollContent)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { stripHeight = $0; report($0) }
                    .mark("library.strip")
                    .offset(y: top.map { p[$0].y } ?? 0)
            }
            .clipped()
        }
        .id(0)
        .contentMargins(.top, nil, for: CCContentMarginPlacement.scrollContent)   // nil with several pages (343bb68...343bba0)
    }
    var body: some View {
        NavigationStack {
            Group {
                if room == .margin {
                    tabs.contentMargins(.bottom, 80, for: CCContentMarginPlacement.scrollContent)
                        .contentMargins(.bottom, 80, for: CCContentMarginPlacement.scrollIndicators)
                } else {
                    tabs.safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 80) }
                }
            }
            .overlay(alignment: .bottom) { Capsule().fill(Color.gray).frame(height: 53).padding(.horizontal, 36).padding(.bottom, 13).mark("library.search") }
            .navigationTitle("Library").navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct MarginCases: View {
    var body: some View {
        // Every case is offered 300 x 200 and stays at the top left of it.
        VStack(alignment: .leading, spacing: 4) {
            cell { MarginTabs(name: "plain") }
            cell { MarginTabs(name: "side").contentMargins(.horizontal, 16, for: CCContentMarginPlacement.scrollContent) }
            cell { MarginTabs(name: "all").contentMargins(.all, EdgeInsets(top: 3, leading: 16, bottom: 5, trailing: 16), for: CCContentMarginPlacement.automatic) }
            cell { MarginTabs(name: "zero").contentMargins(.horizontal, 0, for: CCContentMarginPlacement.scrollContent) }
            cell { Text("A").frame(width: 40, height: 20).mark("pad.inner").modifier(CCSafeAreaPaddingModifier(edges: .horizontal, insets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))) }
            cell { Text("A").frame(width: 40, height: 20).modifier(CCSafeAreaPaddingModifier(edges: .top, insets: EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))) }
            cell {
                ScrollView(.vertical) { VStack(spacing: 0) { ForEach(0..<9, id: \.self) { Text("\($0)").frame(width: 70, height: 40).mark("column.item\($0)") } } }
                    .fixedSize(horizontal: true, vertical: false)
                    .contentMargins(.vertical, 12, for: CCContentMarginPlacement.scrollContent)
            }
        }
    }
    private func cell<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        content().background(GeometryReader { p in Color.yellow.opacity(0.3).preference(key: Sizes.self, value: [p.size]) })
            .frame(width: 300, height: 90, alignment: .topLeading)
    }
    struct Sizes: PreferenceKey {
        static var defaultValue: [CGSize] { [] }
        static func reduce(value: inout [CGSize], nextValue: () -> [CGSize]) { value += nextValue() }
    }
}

@MainActor private func snapshot(_ w: UIWindow, _ name: String) {
    let image = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in _ = w.drawHierarchy(in: w.bounds, afterScreenUpdates: false) }
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cc_out")
    try? image.pngData()?.write(to: dir.appendingPathComponent("margins_\(name).png"))
}

@MainActor @_cdecl("cc_selftest_margins")
public func cc_selftest_margins() {
    let log = CCRoundLog("margins", afterHost: true, timeout: 25)
    var strip: CGFloat = -1, sizes: [CGSize] = []
    func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.6 }
    let model = MarginStage()
    _ = log.host(MarginRoot(stage: model, strip: { strip = $0 }, sizes: { sizes = $0 }), staged: true) { w in
        @MainActor func frame(_ name: String) -> CGRect? { marked(name, in: w).map { $0.convert($0.bounds, to: nil) } }
        @MainActor func list() -> UIScrollView? {
            var v = marked("page0.row0", in: w)
            while let n = v, !(n is UIScrollView) { v = n.superview }
            return v as? UIScrollView
        }
        @MainActor func bottom(_ name: String, _ s: UIScrollView?) {
            guard let s else { return log.check(false, name, "a list", "none") }
            let row = frame("page0.row19"), search = frame("library.search")
            log.check(row != nil && search != nil && row!.maxY <= search!.minY + 0.6 && row!.maxY > search!.minY - 40, name,
                      "the last file ends just above the search bar",
                      "row=\(String(describing: row)) search=\(String(describing: search)) inset=\(s.adjustedContentInset) safe=\(s.safeAreaInsets) indicator=\(s.verticalScrollIndicatorInsets)")
        }
        @MainActor func toEnd(_ s: UIScrollView?) {
            guard let s else { return }
            s.setContentOffset(CGPoint(x: 0, y: s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height), animated: false)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            snapshot(w, "library")
            // Below a Dynamic Island the bar starts some points above the end of the window's safe area.
            var bar = w.safeAreaInsets.top + 44
            var views: [UIView] = [w]
            while let v = views.popLast() {
                if let b = v as? UINavigationBar, !b.isHidden { bar = b.convert(b.bounds, to: nil).maxY; break }
                views += v.subviews
            }
            let chip = frame("library.chip0"), row = frame("page0.row0"), box = frame("library.strip")
            // 48 of chip, 16 + 16 of padding.
            log.check(near(strip, 80), "library.height", "80", "\(strip)")
            log.check(chip.map { near($0.minX, 16) && near($0.height, 48) && near($0.minY, bar + 16) } == true, "library.chip", "x 16, 16 under the bar at \(bar)", "\(String(describing: chip))")
            log.check(row.map { near($0.minY, bar + 80) } == true, "library.row", "right below the tab row", "row=\(String(describing: row)) strip=\(String(describing: box))")
            if let c = marked("library.chip0", in: w) {
                var v: UIView? = c
                while let n = v, !(n is UIScrollView) { v = n.superview }
                let s = v as? UIScrollView
                log.check(s.map { near($0.adjustedContentInset.left, 16) && near($0.contentOffset.x, -16) } == true, "library.inset", "left 16, at the start",
                          "\(String(describing: s?.adjustedContentInset)) offset=\(String(describing: s?.contentOffset)) size=\(String(describing: s?.contentSize)) bounds=\(String(describing: s?.bounds.size))")
            }
            toEnd(list())
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            snapshot(w, "library_end")
            bottom("library.end", list())
            let chip = frame("library.chip0")
            log.check(chip == nil || chip!.maxY < 0, "library.scrolled", "the tab row leaves with the list", "\(String(describing: chip))")
            model.step = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.5) { toEnd(list()) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 7.5) {
            snapshot(w, "native_end")
            // The app's branch before iOS 26: safeAreaInset outside the TabView (9595e4c).
            bottom("library.end.inset", list())
            model.step = 2
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            snapshot(w, "cases")
            let want: [(String, CGSize)] = [
                ("plain", CGSize(width: 300, height: 48)), ("side", CGSize(width: 300, height: 48)), ("all", CGSize(width: 300, height: 56)),
                ("zero", CGSize(width: 300, height: 48)), ("padding.side", CGSize(width: 72, height: 20)), ("padding.top", CGSize(width: 40, height: 30)),
                ("column", CGSize(width: 70, height: 90))]
            log.check(sizes.count == want.count, "cases", "\(want.count)", "\(sizes)")
            for (n, w) in want.enumerated() where n < sizes.count {
                log.check(near(sizes[n].width, w.1.width) && near(sizes[n].height, w.1.height), "size." + w.0, "\(w.1)", "\(sizes[n])")
            }
            let side = frame("side.chip0"), plain = frame("plain.chip0"), all = frame("all.chip0"), zero = frame("zero.chip0")
            log.check(side != nil && plain != nil && near(side!.minX, plain!.minX + 16), "start.side", "16 further right", "\(String(describing: side)) \(String(describing: plain))")
            log.check(all != nil && plain != nil && near(all!.minX, plain!.minX + 16), "start.all", "16 further right", "\(String(describing: all))")
            log.check(zero != nil && plain != nil && near(zero!.minX, plain!.minX), "start.zero", "unchanged", "\(String(describing: zero))")
            log.done()
        }
    }
}

private final class MarginStage: ObservableObject { @Published var step = 0 }
private struct MarginRoot: View {
    @ObservedObject var stage: MarginStage
    let strip: (CGFloat) -> Void
    let sizes: ([CGSize]) -> Void
    var body: some View {
        switch stage.step {
        case 0: MarginLibrary(room: .margin, report: strip)
        case 1: MarginLibrary(room: .native, report: { _ in })
        default: MarginCases().onPreferenceChange(MarginCases.Sizes.self, perform: sizes)
        }
    }
}
#endif
