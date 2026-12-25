#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCTabEditButton: UIButton {
    var edit: (() -> Void)?
    var token: UUID?
}

// The selection alone cannot tell whether the SwiftUI state stayed with
// the correct page. Edit one mounted page and track its state across moves.
private struct CCTabEditPage: UIViewRepresentable, CCTabContent {
    typealias TabValue = Int
    let value: Int
    @State private var edits = 0
    @State private var token = UUID()

    init(value: Int) { self.value = value }
    func makeUIView(context: Context) -> CCTabEditButton {
        let button = CCTabEditButton()
        button.addAction(UIAction { [weak button] _ in button?.edit?() }, for: .touchUpInside)
        return button
    }
    func updateUIView(_ button: CCTabEditButton, context: Context) {
        button.token = token
        button.edit = { edits += 1 }
        button.setTitle("\(value)/\(edits)", for: .normal)
    }
    var _identifiedView: some View {
        CCTab(value: value, content: { self }, label: { Text(String(value)) })._identifiedView
    }
}

private final class CCTabEditState: ObservableObject {
    @Published var values = [21,34,55]
    @Published var selection = 34
}

private struct CCTabEditScreen: View {
    @ObservedObject var model: CCTabEditState
    var body: some View {
        let rows = ForEach(model.values, id: \.self) { CCTabEditPage(value: $0) }
        return TabView(selection: $model.selection) {
            CCTabContentBuilder<Int>.Content(content: rows)
        }
    }
}

private struct CCTabNativeScreen: View {
    @ObservedObject var model: CCTabEditState
    var body: some View {
        TabView(selection: $model.selection) {
            ForEach(model.values, id: \.self) { value in
                CCTabEditPage(value: value).tabItem { Text(String(value)) }.tag(value)
            }
        }
    }
}

@MainActor @_cdecl("cc_selftest_tabidentity")
public func cc_selftest_tabidentity() {
    let model = CCTabEditState()
    ccCheckEdits(model, CCTabEditScreen(model: model), "tabidentity")
}

@MainActor @_cdecl("cc_selftest_tabnative")
public func cc_selftest_tabnative() {
    let model = CCTabEditState()
    ccCheckEdits(model, CCTabNativeScreen(model: model), "tabnative")
}

@MainActor private func ccCheckEdits<V: View>(_ model: CCTabEditState, _ page: V, _ name: String) {
    let log = CCRoundLog(name, afterHost: true)
    _ = log.host(page, staged: true) { w in
        var original: UUID?
        @MainActor func step(_ i: Int) {
            guard !w.isHidden else { return }
            let tests = [("initial",34,1,0), ("edit",34,1,1), ("move",34,0,1),
                         ("neighbor",55,1,0), ("return",34,0,1)]
            let (name,value,index,edits) = tests[i]
            let bar = CCRoundLog.find(UITabBar.self, in: w)
            let items = bar?.items ?? []
            let selected = bar?.selectedItem.flatMap { items.firstIndex(of: $0) } ?? -1
            let button = CCRoundLog.find(CCTabEditButton.self, in: w)
            if i == 0 { original = button?.token }
            let same = original != nil && original == button?.token
            let title = button?.title(for: .normal) ?? "missing"
            log.check(items.count == 3 && model.selection == value && selected == index &&
                      same == (value == 34) && title == "\(value)/\(edits)", name,
                      "\(value)/\(edits) index=\(index) original=\(value == 34)",
                      "\(title) index=\(selected) original=\(same)")
            switch i {
            case 0: button?.sendActions(for: .touchUpInside)
            case 1: model.values = [34,55,21]
            case 2: model.selection = 55
            case 3: model.selection = 34
            default: log.done(); return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { step(i+1) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            log.afterInitialLayout(in: w) { step(0) }
        }
    }
}

// Unlike reordering an existing item, replacing a page must never give
// its new owner the old one's local edits. Check two consecutive swaps.
@MainActor @_cdecl("cc_selftest_tabreplacement")
public func cc_selftest_tabreplacement() {
    let log = CCRoundLog("tabreplacement", afterHost: true), model = CCTabEditState()
    _ = log.host(CCTabEditScreen(model: model), staged: true) { window in
        var tokens = Set<UUID>()
        var current: UUID?
        @MainActor func step(_ i: Int) {
            guard !window.isHidden else { return }
            let cases = [(34, 0), (34, 1), (89, 0), (89, 1), (144, 0)]
            let (value, edits) = cases[i]
            let button = CCRoundLog.find(CCTabEditButton.self, in: window)
            let title = button?.title(for: .normal) ?? "missing"
            let bar = CCRoundLog.find(UITabBar.self, in: window)
            let selected = bar?.selectedItem.flatMap { bar?.items?.firstIndex(of: $0) }
            let identity: Bool
            if edits == 0, let token = button?.token {
                identity = tokens.insert(token).inserted
                current = token
            } else {
                identity = current != nil && current == button?.token
            }
            log.check(selected == 1 && model.selection == value && title == "\(value)/\(edits)" && identity,
                      "page\(i)", "independent \(value)/\(edits) in slot 1",
                      "\(title) index=\(selected ?? -1) identity=\(identity)")
            guard i + 1 < cases.count else { log.done(); return }
            if edits == 0 {
                button?.sendActions(for: .touchUpInside)
            } else {
                let next = cases[i + 1].0
                model.values = [21, next, 55]
                model.selection = next
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { step(i + 1) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            log.afterInitialLayout(in: window) { step(0) }
        }
    }
}
#endif
