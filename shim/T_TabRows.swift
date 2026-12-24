#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// ForEach's iOS 16 initializer requires View elements. A representable gives
// the test row a genuine primitive View body and also lets us assert the
// selected value in UIKit after the order changes.
private final class CCTabRowLabel: UILabel {}

private struct CCTabRow: UIViewRepresentable, CCTabContent {
    typealias TabValue = Int
    let value: Int
    func makeUIView(context: Context) -> CCTabRowLabel {
        let label = CCTabRowLabel()
        label.textAlignment = .center
        return label
    }
    func updateUIView(_ label: CCTabRowLabel, context: Context) {
        label.text = String(value)
    }
    var _identifiedView: some View {
        CCTab(value: value, content: { self }, label: { Text(String(value)) })._identifiedView
    }
}

private final class CCTabRowState: ObservableObject {
    @Published var values = [21, 34, 55]
    @Published var selection = 34
}
private struct CCTabRowsView: View {
    @ObservedObject var state: CCTabRowState
    var body: some View {
        let rows = ForEach(state.values, id: \.self) { CCTabRow(value: $0) }
        return TabView(selection: $state.selection) {
            CCTabContentBuilder<Int>.Content(content: rows)
        }
    }
}

@MainActor @_cdecl("cc_selftest_tabrows")
public func cc_selftest_tabrows() {
    let log = CCRoundLog("tabrows"), state = CCTabRowState()
    guard let w = log.host(CCTabRowsView(state: state)) else { return }
    let cases = [("initial", 34, 1), ("change", 55, 2), ("reorder", 55, 0), ("last", 34, 2)]
    for (i, test) in cases.enumerated() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85 * Double(i + 1)) {
            let bar = CCRoundLog.find(UITabBar.self, in: w)
            let items = bar?.items ?? []
            let selected = bar?.selectedItem.flatMap { items.firstIndex(of: $0) } ?? -1
            let page = CCRoundLog.find(CCTabRowLabel.self, in: w)?.text ?? "none"
            let (name, value, index) = test
            log.check(items.count == 3 && state.selection == value &&
                      selected == index && page == String(value), name,
                      "page=\(value) index=\(index)",
                      "page=\(page) binding=\(state.selection) index=\(selected) count=\(items.count)")
            switch i {
            case 0: state.selection = 55
            case 1: state.values = [55, 21, 34]
            case 2: state.selection = 34
            default: log.done()
            }
        }
    }
}
#endif
