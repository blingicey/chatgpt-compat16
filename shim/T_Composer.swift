#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Local UI fixture. Nothing in this view looks up app windows, session data or services.
private final class CCComposerDrafts: ObservableObject {
    @Published private(set) var room = 1
    @Published private(set) var drafts = [Int: String]()
    @Published private(set) var pending: (room: Int, text: String)?
    @Published var lift: CGFloat = 0
    @Published var preview = false
    private var worker: Task<Void, Never>?
    private(set) var stopped = 0
    private(set) var completed = 0
    var editorChanges = 0
    var editing = false
    weak var sendButton: UIButton?
    weak var previewButton: UIButton?
    weak var previewImage: UIImageView?

    var text: String { drafts[room] ?? "" }

    func select(_ next: Int) {
        room = next
        preview = false
    }

    func replace(_ value: String) {
        guard text != value else { return }
        drafts[room] = value
        editorChanges += 1
    }

    @MainActor func sendOrStop() {
        if let request = pending {
            worker?.cancel()
            worker = nil
            pending = nil
            drafts[request.room] = request.text
            return
        }
        guard !text.isEmpty else { return }
        pending = (room, text)
        drafts[room] = ""
        // A cancellable local delay represents an in-flight operation; there is no URL or data task.
        worker = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: 850_000_000)
                try Task.checkCancellation()
            } catch {
                self?.stopped += 1
                return
            }
            self?.completed += 1
            self?.pending = nil
            self?.worker = nil
        }
    }
}

private struct CCComposerEditor: UIViewRepresentable {
    @ObservedObject var state: CCComposerDrafts
    final class Coordinator: NSObject, UITextViewDelegate {
        let state: CCComposerDrafts
        init(_ state: CCComposerDrafts) { self.state = state }
        func textViewDidChange(_ textView: UITextView) { state.replace(textView.text ?? "") }
        func textViewDidBeginEditing(_ textView: UITextView) { state.editing = true }
        func textViewDidEndEditing(_ textView: UITextView) { state.editing = false }
    }
    func makeCoordinator() -> Coordinator { Coordinator(state) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.font = .systemFont(ofSize: 16)
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.inputView = UIView(frame: .zero)
        view.delegate = context.coordinator
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        // Do not reset the selection or overwrite an in-progress input method composition.
        if view.markedTextRange == nil && view.text != state.text { view.text = state.text }
        view.isEditable = state.pending == nil
    }
}

private struct CCComposerButton: UIViewRepresentable {
    @ObservedObject var state: CCComposerDrafts
    let send: Bool
    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        if send { state.sendButton = button } else { state.previewButton = button }
        let action = UIAction { [weak state = self.state, send = self.send] _ in
            DispatchQueue.main.async { [weak state] in
                if send { state?.sendOrStop() } else { state?.preview.toggle() }
            }
        }
        button.addAction(action, for: .primaryActionTriggered)
        return button
    }
    func updateUIView(_ button: UIButton, context: Context) {
        let title = send ? (state.pending == nil ? "Send" : "Stop") : "File"
        button.setTitle(title, for: .normal)
        button.isEnabled = !send || state.pending != nil || !state.text.isEmpty
    }
}

private struct CCComposerPreview: UIViewRepresentable {
    let state: CCComposerDrafts
    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView(image: UIImage(systemName: "doc.text"))
        view.contentMode = .scaleAspectFit
        state.previewImage = view
        return view
    }
    func updateUIView(_ view: UIImageView, context: Context) {}
}

private struct CCComposerScreen: View {
    @ObservedObject var state: CCComposerDrafts
    var body: some View {
        VStack(spacing: 8) {
            Text("Room \(state.room)")
            Spacer(minLength: 0)
            if state.preview { CCComposerPreview(state: state).frame(width: 44, height: 44) }
            HStack(spacing: 6) {
                CCComposerButton(state: state, send: false).frame(width: 50, height: 44)
                CCComposerEditor(state: state).frame(height: state.text.contains("\n") ? 76 : 48)
                // SwiftUI also writes UIControl.isEnabled from the representable's environment.
                CCComposerButton(state: state, send: true)
                    .disabled(state.pending == nil && state.text.isEmpty)
                    .frame(width: 56, height: 44)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, state.lift)
        .ignoresSafeArea(.keyboard)
    }
}

// Calling the newer API from an annotated C entry on 16 exercises the shim's
// UIControl.performPrimaryAction implementation with real target/action dispatch.
@available(iOS 17.4, *)
@MainActor @_cdecl("cc_selftest_composer")
public func ccSelftestComposer() {
    let log = CCRoundLog("composer"), state = CCComposerDrafts()
    guard let window = log.host(CCComposerScreen(state: state)) else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
        guard let editor = CCRoundLog.find(UITextView.self, in: window),
              let send = state.sendButton, let preview = state.previewButton else {
            log.check(false, "controls", "text view and buttons", "missing")
            log.done()
            return
        }
        let draft = "hello\nworld"
        let singleHeight = editor.bounds.height
        var restoredBottom: CGFloat = 0
        @MainActor func bottom() -> CGFloat { editor.convert(editor.bounds, to: window).maxY }
        @MainActor func checkText(_ id: String, _ wanted: String) {
            log.check(editor.window === window && editor.text == wanted && state.text == wanted,
                      id, "visible text equals draft", "editor=\(editor.text?.utf16.count ?? -1) draft=\(state.text.utf16.count)")
        }
        let steps: [@MainActor () -> Void] = [
            {
                log.check(!send.isEnabled && editor.isEditable && singleHeight > 0, "empty",
                          "disabled send and visible editor", "enabled=\(send.isEnabled) height=\(singleHeight)")
                _ = editor.becomeFirstResponder()
            }, {
                log.check(editor.isFirstResponder && state.editing, "focus", "active editor",
                          "first=\(editor.isFirstResponder) editing=\(state.editing)")
                editor.insertText("hello")
            }, {
                checkText("insert", "hello")
                editor.insertText("\n")
                editor.insertText("world")
            }, {
                checkText("newline", draft)
                log.check(editor.bounds.height > singleHeight + 16 && editor.selectedRange.location == draft.utf16.count &&
                          state.editorChanges >= 2 && editor.isFirstResponder, "growth",
                          "larger editor, insertion point at end and retained focus",
                          "height=\(editor.bounds.height) caret=\(editor.selectedRange.location) events=\(state.editorChanges)")
                restoredBottom = bottom()
                state.lift = 126
            }, {
                let rise = restoredBottom - bottom()
                log.check(abs(rise - 126) < 2 && editor.isFirstResponder, "keyboard",
                          "126 pt rise with focus", "rise=\(rise) focus=\(editor.isFirstResponder)")
                state.lift = 0
                preview.performPrimaryAction()
            }, {
                let image = state.previewImage
                log.check(image?.window === window && image?.image != nil && (image?.bounds.width ?? 0) > 20,
                          "preview", "visible preview image", "visible=\(image?.window === window)")
                log.check(abs(restoredBottom - bottom()) < 2, "dismissInset", "original editor position",
                          "delta=\(restoredBottom - bottom())")
                state.select(2)
            }, {
                checkText("secondEmpty", "")
                log.check(!send.isEnabled, "secondDisabled", "disabled Send", "enabled=\(send.isEnabled)")
                log.check(state.previewImage?.window == nil, "previewIsolation", "preview gone",
                          "visible=\(state.previewImage?.window != nil)")
                editor.insertText("other")
            }, {
                checkText("secondDraft", "other")
                state.select(1)
            }, {
                checkText("firstRestored", draft)
                log.check(send.isEnabled && send.currentTitle == "Send", "ready", "enabled Send",
                          "enabled=\(send.isEnabled) title=\(send.currentTitle ?? "-")")
                send.performPrimaryAction()
            }, {
                checkText("optimisticClear", "")
                log.check(state.pending?.text == draft && send.currentTitle == "Stop" && send.isEnabled,
                          "pending", "stop available", "pending=\(state.pending != nil) title=\(send.currentTitle ?? "-")")
                send.performPrimaryAction()
            }, {
                checkText("cancelRestore", draft)
                log.check(state.pending == nil && state.stopped == 1 && editor.isEditable, "cancel",
                          "one cancelled task", "stopped=\(state.stopped) editable=\(editor.isEditable)")
                state.select(2)
            }, {
                checkText("secondPreserved", "other")
                state.select(1)
            }, {
                checkText("noLateClear", draft)
                log.check(state.completed == 0 && state.stopped == 1 && send.currentTitle == "Send",
                          "noLateCommit", "no completion after deadline", "completed=\(state.completed)")
                _ = editor.resignFirstResponder()
            }, {
                log.check(!editor.isFirstResponder && !state.editing, "blur", "resigned",
                          "first=\(editor.isFirstResponder) editing=\(state.editing)")
                log.done()
            }
        ]
        for (i, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.37 * Double(i)) { step() }
        }
    }
}
#endif
