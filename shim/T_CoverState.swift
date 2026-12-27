#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Recheck the previously covered specializations with the same lifecycle
// oracle as the new targets. Reuse only the fixture's typed ForEach adapter.
private enum CoverPage: Int, CaseIterable, Identifiable {
    case a, b
    var id: Self { self }
}
private struct CoverPages: View {
    let n: Int
    var body: some View {
        let rows = ccSpaceRows(CoverPage.allCases) { page in
            CCTab(value: page.id) {
                Text(verbatim: "\(n + page.rawValue)").toolbarVisibility(.hidden, for: .tabBar)
            }
        }
        return TabView(selection: Binding<CoverPage>.constant(n == 1 ? .b : .a)) {
            CCTabContentBuilder<CoverPage>.Content(content: rows)
        }.tabViewStyle(CCTabBarOnlyTabViewStyle())
    }
}

private struct CoverScroll: View {
    let n: Int
    @CCLazyState var position = CCScrollPosition(idType: Int.self, edge: .top)
    @CCLazyState var selected: Int? = nil
    var body: some View {
        ScrollView {
            LazyVStack {
                ForEach(0..<4, id: \.self) { i in
                    Text(verbatim: "\(n + i)").containerRelativeFrame(.horizontal)
                        .onScrollVisibilityChange { _ in }
                }
            }.scrollTargetLayout()
        }.scrollClipDisabled()
            .scrollPosition($position, anchor: .top)
            .scrollPosition(id: $selected, anchor: .top)
            .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())
            .onScrollPhaseChange { (_: CCScrollPhase, _: CCScrollPhase) in }
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, _ in }
            .contentMargins(.horizontal, CGFloat(n), for: CCContentMarginPlacement.scrollContent)
            .g16_scrollBounceBehavior(.always, axes: .vertical)
    }
}

private struct CoverStored: ShapeStyle, Hashable {
    let color: Color
    func _apply(to shape: inout _ShapeStyle_Shape) { color._apply(to: &shape) }
}

private enum CoverFlag: CCContainerValueKey { static let defaultValue = false }
private extension CCContainerValues {
    var coverFlag: Bool {
        get { self[CoverFlag.self] }
        set { self[CoverFlag.self] = newValue }
    }
}

@MainActor @_cdecl("cc_selftest_coverstate")
public func cc_selftest_coverstate() {
    coverRun("coverstate", [
        CoverCase("lazyScroll") { n, _ in CoverScroll(n: n) },
        CoverCase("pages") { n, _ in CoverPages(n: n) },
        CoverCase("tabTuple") { n, _ in
            TabView(selection: Binding<Int>.constant(n == 1 ? 22 : 11)) {
                CCTab("A", systemImage: "1.circle", value: 11) { Text("A") }
                CCTab("B", systemImage: "2.circle", value: 22) { Text("B") }.badge(n)
                CCTab("C", systemImage: "3.circle", value: 33) { Text("C") }
            }
        },
        CoverCase("groups") { n, _ in
            Group(subviews: TupleView((Text(verbatim: "\(n)"), Text("B")))) { (children: CCSubviewsCollection) in
                if children.count == 2 { HStack { children[children.startIndex]; children[1..<2] } }
            }
        },
        CoverCase("eachRow") { n, _ in
            VStack {
                ForEach(subviews: TupleView((Text("A"), EmptyView(), Text(verbatim: "\(n)")))) { (row: CCSubview) in row }
            }
        },
        CoverCase("eachSection") { n, _ in
            VStack {
                ForEach(sections: TupleView((CCSection(header: Text("A")) { Text(verbatim: "\(n)") },
                                            CCSection(header: Text("B")) { Text("C") }))) { (s: CCSectionConfiguration) in
                    VStack { s.header; s.content }
                }
            }
        },
        CoverCase("containerKey") { n, p in
            CCGroupElementsOfContent(subviews: Text("A").containerValue(\.coverFlag, n != 1)) { rows in
                let _ = p.require(n, rows.first?.containerValues.coverFlag == (n != 1))
                return rows
            }
        },
        CoverCase("stroke") { n, _ in
            let shape = RoundedRectangle(cornerRadius: CGFloat(4+n))
            HStack {
                CCStrokeBorderShapeView(shape: shape, style: Color.gray, strokeStyle: StrokeStyle(lineWidth: 1),
                                        isAntialiased: true, background: EmptyView())
                CCStrokeShapeView(shape: shape, style: Color.gray, strokeStyle: StrokeStyle(lineWidth: 1),
                                  isAntialiased: true, background: EmptyView())
            }.modifier(CC_LayoutDirectionBehaviorEffect(behavior: .mirrors))
        },
        CoverCase("styleColor") { n, _ in
            cc_Color_init_resolvableStyle(CoverStored(color: n == 1 ? .blue : .green))
        },
        CoverCase("events") { n, _ in
            Text(verbatim: "\(n)")
                .onChange(of: n, initial: true) { _, _ in }
                .onChange(of: n == 1, initial: true) {}
        },
        CoverCase("directory") { n, _ in
            NavigationStack {
                Text(verbatim: "\(n)").searchable(text: .constant(""), isPresented: .constant(false), prompt: Text("A"))
                    .navigationDestination(item: Binding<Int?>.constant(nil)) { item in Text(verbatim: "\(item)") }
            }
        },
        CoverCase("policy") { n, _ in
            Text(verbatim: "\(n)").presentationDetents([.medium, .large])
                .g16_presentationBackground(Color.gray)
                .g16_presentationCornerRadius(CGFloat(16+n))
                .g16_presentationContentInteraction(.resizes)
                .g16_presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .g16_presentationCompactAdaptation(.automatic)
        }
    ])
}
#endif
