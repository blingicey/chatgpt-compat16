#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Built by libswiftSynchronization, where Section is the system type.
@_silgen_name("cc_real_section")
private func ccWindowSection<P: View, C: View, F: View>(header: P, footer: F, content: C) -> AnyView

private struct CCGroupGeometry: View {
    let count: Int
    private func cell(_ i: Int) -> some View {
        Color.blue.frame(width: 28 + CGFloat(i%100), height: 18).background(CCWindowMark(i))
    }
    private func section(_ k: Int) -> some View {
        let head = cell(k), row = cell(k+1), foot = cell(k+2)
        return List {
            if k == 10 {
                CCSection(header: head, footer: foot) { row }
            } else {
                ccWindowSection(header: head, footer: foot, content: row)
            }
        }.listStyle(.plain).frame(width: 260, height: 154)
    }
    private func empty(_ k: Int) -> some View {
        Group {
            if k == 20 {
                CCContentUnavailableView(label: { cell(k) }, description: { cell(k+1) }, actions: { cell(k+2) })
            } else {
                VStack(spacing: 12) { cell(k); cell(k+1); cell(k+2) }
                    .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.frame(width: 260, height: 140)
    }
    var body: some View {
        VStack(spacing: 4) {
            Group(subviews: ForEach(0..<count, id: \.self) { cell($0) }) { values in
                HStack(alignment: .bottom) { ForEach(values) { $0 } }
            }.frame(height: 24)
            HStack(alignment: .bottom) { ForEach(0..<count, id: \.self) { cell(100+$0) } }.frame(height: 24)
            section(10)
            section(110)
            empty(20)
            empty(120)
        }
    }
}

@MainActor @_cdecl("cc_selftest_layoutgroups")
public func cc_selftest_layoutgroups() {
    let log = CCRoundLog("layoutgroups", afterHost: true, timeout: 90)
    _ = log.host(CCGroupGeometry(count: 3), staged: true) { w in
        log.afterInitialLayout(in: w) {
            let boxes = CCWindowBox.all(w)
            for (k,dy) in [(0,-28),(10,-158),(20,-144)] {
                for i in k..<k+3 {
                    ccCompareWindow(log, "group.\(i)", boxes[i]?.rect, boxes[i+100]?.rect, dy: CGFloat(dy))
                }
            }
            log.done()
        }
    }
}

private struct CCLayoutPage: Identifiable { let id: Int }
private final class CCLayoutSelection: ObservableObject { @Published var index = 0 }
private struct CCLayoutTabs: View {
    @ObservedObject var model: CCLayoutSelection
    let pages = (0..<4).map { CCLayoutPage(id:$0) }
    private func page(_ k: Int) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                Color.blue.frame(height: 30).background(CCWindowMark(k))
                Color.gray.frame(height: 360)
            }
        }.background(CCWindowMark(10+k))
    }
    var body: some View {
        let rows = ccSpaceRows(pages) { p in
            CCTab(value: p.id) { page(p.id).toolbarVisibility(.hidden, for: .tabBar) }
        }
        VStack(spacing: 20) {
            TabView(selection: $model.index) {
                CCTabContentBuilder<Int>.Content(content: rows)
            }.tabViewStyle(CCTabBarOnlyTabViewStyle())
                // CGF 343bbb8 passes nil for count > 1, otherwise 16.
                .contentMargins(.top, pages.count > 1 ? nil : 16, for: CCContentMarginPlacement.scrollContent)
                .frame(width: 300, height: 240)
            TabView(selection: $model.index) {
                ForEach(pages) { p in
                    page(100+p.id).toolbar(.hidden, for: .tabBar).tabItem { EmptyView() }.tag(p.id)
                }
            }.tabViewStyle(DefaultTabViewStyle())
                .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(width: 0, height: 16) }
                .frame(width: 300, height: 240)
        }
    }
}
@MainActor @_cdecl("cc_selftest_layouttabs")
public func cc_selftest_layouttabs() {
    let log = CCRoundLog("layouttabs", afterHost: true, timeout: 90), model = CCLayoutSelection()
    _ = log.host(CCLayoutTabs(model: model), staged: true) { w in
        @MainActor func step(_ i: Int) {
            guard i < 4 else { log.done(); return }
            model.index = i
            log.afterInitialLayout(in: w) {
                let b = CCWindowBox.all(w)
                for k in [i,i+10] {
                    ccCompareWindow(log, "tab.\(k)", b[k]?.rect, b[100+k]?.rect, dy: -260)
                }
                step(i+1)
            }
        }
        step(0)
    }
}
#endif
