#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private enum CCFirstFlag: CCContainerValueKey { static let defaultValue = false }
private enum CCSecondFlag: CCContainerValueKey { static let defaultValue = false }
private extension CCContainerValues {
    var firstFlag: Bool {
        get { self[CCFirstFlag.self] }
        set { self[CCFirstFlag.self] = newValue }
    }
    var secondFlag: Bool {
        get { self[CCSecondFlag.self] }
        set { self[CCSecondFlag.self] = newValue }
    }
}

private final class CCModifierState: ObservableObject {
    @Published var value = 0
    @Published var other = 0
    var events = [Int]()
    var flags: [Bool] = []
    var taps = 0
}

private final class CCTestItemButton: UIButton {}
private struct CCTestItem: UIViewRepresentable {
    let state: CCModifierState
    func makeUIView(context: Context) -> CCTestItemButton {
        let item = CCTestItemButton()
        item.setTitle("Probe", for: .normal)
        item.addAction(UIAction { _ in state.taps += 1 }, for: .touchUpInside)
        return item
    }
    func updateUIView(_ view: CCTestItemButton, context: Context) {}
}
private struct CCModifierScreen: View {
    @ObservedObject var state: CCModifierState

    private func inspect(_ children: CCSubviewsCollection) -> some View {
        if let row = children.first {
            state.flags = [row.containerValues.firstFlag, row.containerValues.secondFlag]
        }
        return children
    }

    var body: some View {
        let observed = state.value
        return VStack {
            CCGroupElementsOfContent(subviews: Text("flags")
                .containerValue(\.firstFlag, true)
                .containerValue(\.secondFlag, true), transform: inspect)
            Text("\(observed) \(state.other)")
                .modifier(CC_ValueTransactionModifier(value: observed) { _ in
                    DispatchQueue.main.async { state.events.append(observed) }
                })
        }
    }
}

private struct CCToolbarScreen: View {
    let state: CCModifierState
    var body: some View {
        NavigationView {
            Text("Actions").toolbar {
                CCLimitedAvailabilityToolbarContent(erasing:
                    ToolbarItem(id: "probe", placement: .navigationBarTrailing) { CCTestItem(state: state) })
            }
        }.navigationViewStyle(.stack)
    }
}

@MainActor @_cdecl("cc_selftest_toolbar")
public func cc_selftest_toolbar() {
    let log = CCRoundLog("toolbar"), state = CCModifierState()
    guard let w = log.host(CCToolbarScreen(state: state)) else { return }
    fputs("[GPTCompat16][selftest:toolbar] mounted\n", stderr)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
        let item = CCRoundLog.find(CCTestItemButton.self, in: w)
        let visible = item.map { !$0.isHidden && $0.window === w && !$0.bounds.isEmpty } == true
        log.check(visible, "toolbar", "button on screen", "\(visible)")
        item?.sendActions(for: .touchUpInside)
        log.check(state.taps == 1, "action", "one tap", "\(state.taps)")
        log.done()
    }
}

@MainActor @_cdecl("cc_selftest_modifiers")
public func cc_selftest_modifiers() {
    let log = CCRoundLog("modifiers"), state = CCModifierState()
    guard log.host(CCModifierScreen(state: state)) != nil else { return }
    fputs("[GPTCompat16][selftest:modifiers] mounted\n", stderr)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
        log.check(state.flags == [true, true], "traits", "true,true", "\(state.flags)")
        state.other = 1
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
        log.check(state.events.isEmpty, "initial", "[]", "\(state.events)")
        state.value = 1
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
        log.check(state.events == [1], "change", "[1]", "\(state.events)")
        state.other = 2
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
        log.check(state.events == [1], "unrelated", "[1]", "\(state.events)")
        state.value = 2
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) {
        log.check(state.events == [1, 2], "changeAgain", "[1, 2]", "\(state.events)")
        log.done()
    }
}
#endif
