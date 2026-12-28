#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// The entry rule of FocusDiag.m: in the first seconds and until the first touch, the composer does not keep a focus
// the app asked for; the first request after a touch does, and so does any later one. The wrapper follows the app's:
// a binding drives become/resign, and the delegate writes the real state back.
@_silgen_name("gptc_test_focus_entry") private func ccFocusEntry(_ state: Int32)

private final class CCMessageInputUITextView: UITextView {}     // the rule matches this name
private final class CCOtherInputTextView: UITextView {}

private final class CCEntryState: ObservableObject {
    @Published var focused = false
    var begins = 0, ends = 0
}

private struct CCEntryInput: UIViewRepresentable {
    @Binding var focused: Bool
    let state: CCEntryState
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CCEntryInput
        init(_ parent: CCEntryInput) { self.parent = parent }
        func textViewDidBeginEditing(_ view: UITextView) { parent.state.begins += 1; parent.focused = true }
        func textViewDidEndEditing(_ view: UITextView) { parent.state.ends += 1; parent.focused = false }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> CCMessageInputUITextView {
        let view = CCMessageInputUITextView()
        view.delegate = context.coordinator
        return view
    }
    func updateUIView(_ view: CCMessageInputUITextView, context: Context) {
        context.coordinator.parent = self
        guard focused != view.isFirstResponder else { return }
        // After the update: the delegate writes the binding.
        DispatchQueue.main.async {
            let want = context.coordinator.parent.focused
            if want != view.isFirstResponder { _ = want ? view.becomeFirstResponder() : view.resignFirstResponder() }
        }
    }
}

private struct CCEntryRoot: View {
    @ObservedObject var state: CCEntryState
    var body: some View { CCEntryInput(focused: $state.focused, state: state).frame(width: 287, height: 49) }
}

@MainActor @_cdecl("cc_selftest_entry")
public func cc_selftest_entry() {
    let log = CCRoundLog("entry", afterHost: true, timeout: 30), state = CCEntryState()
    _ = log.host(CCEntryRoot(state: state), staged: true) { window in
        // The staged root is assigned now and laid out later: wait for its text view.
        @MainActor func wait(_ left: Int) {
            if let input = CCRoundLog.find(CCMessageInputUITextView.self, in: window) { ccEntrySteps(log, state, window, input); return }
            guard left > 0 else { log.check(false, "input", "a text view", "none"); log.done(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { wait(left - 1) }
        }
        wait(100)
    }
}

@MainActor private func ccEntrySteps(_ log: CCRoundLog, _ state: CCEntryState, _ window: UIWindow, _ input: CCMessageInputUITextView) {
    let other = CCOtherInputTextView(frame: CGRect(x: 20, y: 400, width: 200, height: 40))
    window.addSubview(other)
    typealias Step = (name: String, act: @MainActor () -> Void, first: Bool, begins: Int, ends: Int)
    let steps: [Step] = [
        // the app's own request on entry: given back, and the app's state follows
        ("entry", { ccFocusEntry(0); state.focused = true }, false, 1, 1),
        // the first request after a touch holds
        ("afterTouch", { ccFocusEntry(1); state.focused = true }, true, 2, 1),
        ("dismiss", { state.focused = false }, false, 2, 2),
        // a touch between the request and the answer wins
        ("touchBetween", { ccFocusEntry(0); _ = input.becomeFirstResponder(); ccFocusEntry(1) }, true, 3, 2),
        // other text inputs are not concerned
        ("otherInput", { ccFocusEntry(0); _ = other.becomeFirstResponder() }, false, 3, 3),
        // when the time is over nothing is taken back, touch or not
        ("late", { ccFocusEntry(2); state.focused = true }, true, 4, 3),
        // an app that insists is not fought forever: twice, then the focus stays
        ("insists", {
            _ = input.resignFirstResponder()
            ccFocusEntry(0)
            @MainActor func again(_ n: Int) {
                if !input.isFirstResponder { _ = input.becomeFirstResponder() }
                if n > 1 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { again(n - 1) } }
            }
            again(8)
        }, true, 7, 6)
    ]
    @MainActor func run(_ rest: ArraySlice<Step>) {
        guard let step = rest.first else { other.removeFromSuperview(); ccFocusEntry(1); log.done(); return }
        step.act()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            let ok = input.isFirstResponder == step.first && state.focused == step.first &&
                state.begins == step.begins && state.ends == step.ends &&
                other.isFirstResponder == (step.name == "otherInput")
            log.check(ok, step.name, "first=\(step.first) begins=\(step.begins) ends=\(step.ends)",
                      "first=\(input.isFirstResponder) state=\(state.focused) begins=\(state.begins) ends=\(state.ends) other=\(other.isFirstResponder)")
            run(rest.dropFirst())
        }
    }
    run(steps[...])
}
#endif
