#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCTabSelection: ObservableObject {
    @Published var selection = 11
    var showing = Set<Int>()
}

private struct CCTabScreen: View {
    @ObservedObject var state: CCTabSelection
    func page(_ n: Int) -> some View {
        Text("Page \(n)")
            .onAppear { state.showing.insert(n) }
            .onDisappear { state.showing.remove(n) }
    }
    var body: some View {
        TabView(selection: $state.selection) {
            CCTab("One", systemImage: "1.circle", value: 11) { page(11) }
            CCTab("Two", systemImage: "2.circle", value: 22) { page(22) }.badge(7)
            CCTab("Three", systemImage: "3.circle", value: 33) { page(33) }
        }
    }
}

@MainActor @_cdecl("cc_selftest_tabs")
public func cc_selftest_tabs() {
    let log = CCRoundLog("tabs"), state = CCTabSelection()
    guard let window = log.host(CCTabScreen(state: state)) else { return }
    let values = [11, 33, 22, 11]
    // Scheduling the whole sequence up front can fire successive checks
    // in a single main-queue drain. Give each selection the same 0.8 s
    // minimum and actual presentation frames. Keep the overall deadline.
    @MainActor func step(_ i: Int) {
        let value = values[i], earliest = DispatchTime.now() + 0.8
        log.afterInitialLayout(in: window) {
            DispatchQueue.main.asyncAfter(deadline: earliest) {
                guard !window.isHidden else { return }
                log.trace("select\(i)")
                let bar = CCRoundLog.find(UITabBar.self, in: window)
                let items = bar?.items ?? []
                if i == 0 {
                    log.check(items.count == 3, "count", "3", "\(items.count)")
                    let badge = items.dropFirst().first?.badgeValue
                    log.check(badge == "7", "badge", "7", badge ?? "none")
                }
                let selected = bar?.selectedItem.flatMap { items.firstIndex(of: $0) } ?? -1
                log.check(state.showing == [value] && selected == value / 11 - 1,
                          "select\(i)", "page=\(value) tab=\(value / 11 - 1)",
                          "pages=\(state.showing.sorted()) tab=\(selected)")
                if i + 1 < values.count {
                    state.selection = values[i + 1]
                    step(i + 1)
                } else { log.done() }
            }
        }
    }
    step(0)
}
#endif
