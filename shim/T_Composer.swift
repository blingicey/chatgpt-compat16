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
    let conversation: CCDailyConversation?

    init(conversation: CCDailyConversation? = nil) { self.conversation = conversation }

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
        worker = Task { @MainActor [weak self, conversation = self.conversation] in
            do {
                if let conversation, let request = self?.pending {
                    conversation.start(room: request.room, text: request.text)
                    for line in CCDailyConversation.lines {
                        try await Task.sleep(nanoseconds: 135_000_000)
                        try Task.checkCancellation()
                        conversation.append(line)
                    }
                } else {
                    try await Task.sleep(nanoseconds: 850_000_000)
                }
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
            if let conversation = state.conversation {
                CCDailyHistory(conversation: conversation, room: state.room)
            } else {
                Spacer(minLength: 0)
            }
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

// Independent, deterministic conversation for the daily integration test. A
// native label makes the displayed reply observable separately from its model.
private final class CCDailyConversation: ObservableObject {
    static let lines = [
        "A short walk for tomorrow", "Meet at the station.", "Take the riverside path.",
        "Turn left at the bridge.", "Follow the blue signs.", "Stop by the old library.",
        "Walk through the park.", "Rest near the fountain.", "Find the small cafe.",
        "Leave time for lunch.", "Return via the market.", "Allow about two hours."
    ]
    @Published private(set) var reply = ""
    @Published private(set) var sent = ""
    private(set) var room = 0
    private(set) var count = 0
    weak var rendered: UILabel?
    var updates = 0

    func start(room: Int, text: String) {
        self.room = room
        count = 0
        reply = ""
        sent = text
    }
    func append(_ line: String) {
        count += 1
        reply += (count == 1 ? "" : "\n") + line
    }
}

private struct CCDailyLabel: UIViewRepresentable {
    let conversation: CCDailyConversation
    let text: String
    func makeUIView(context: Context) -> UILabel {
        let view = UILabel()
        view.numberOfLines = 0
        view.font = .systemFont(ofSize: 15)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }
    func updateUIView(_ view: UILabel, context: Context) {
        if view.text != text { conversation.updates += 1 }
        view.text = text
        conversation.rendered = view
    }
}

private struct CCDailyHistory: View {
    @ObservedObject var conversation: CCDailyConversation
    let room: Int
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<56, id: \.self) { index in
                    Text(verbatim: "Room \(room) / message \(index)")
                        .frame(maxWidth: .infinity, alignment: index % 2 == 0 ? .leading : .trailing)
                        .frame(height: 42)
                }
                if conversation.room == room {
                    Text(verbatim: conversation.sent)
                        .frame(maxWidth: .infinity, alignment: .trailing).frame(height: 42)
                    CCDailyLabel(conversation: conversation, text: conversation.reply)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: 8 + CGFloat(max(1, conversation.count)) * 22)
                }
            }
        }
        .defaultScrollAnchor(.bottom)
    }
}

@available(iOS 17.4, *)
@MainActor @_cdecl("cc_selftest_daily")
public func ccSelftestDaily() {
    let log = CCRoundLog("daily"), conversation = CCDailyConversation()
    let deadline = DispatchTime.now() + 7.35
    let state = CCComposerDrafts(conversation: conversation)
    guard let window = log.host(CCComposerScreen(state: state), staged: true) else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
        @MainActor func history(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, !(scroll is UITextView), scroll.contentSize.height > 1000 {
                return scroll
            }
            for child in view.subviews { if let found = history(child) { return found } }
            return nil
        }
        guard let editor = CCRoundLog.find(UITextView.self, in: window),
              let send = state.sendButton, let scroll = history(window) else {
            log.check(false, "controls", "long history, editor and send button", "missing")
            log.done()
            return
        }
        let expected = CCDailyConversation.lines.joined(separator: "\n")
        let question = "Plan a walk", draft = "Keep this", other = "Room two"
        let originalHeight = scroll.contentSize.height, viewport = scroll.bounds.height
        @MainActor func bottomGap() -> CGFloat {
            scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height - scroll.contentOffset.y
        }
        @MainActor func tail(_ name: String, _ extra: Bool = true) {
            let gap = bottomGap()
            log.check(scroll.window === window && abs(gap) < 3 && extra, name, "bottom within 3 pt and expected sizes",
                      "gap=\(gap) content=\(scroll.contentSize.height) viewport=\(scroll.bounds.height)")
        }
        @MainActor func displayed(_ name: String) {
            let label = conversation.rendered
            let rect = label?.convert(label?.bounds ?? .zero, to: scroll) ?? .zero
            let visible = label?.window === window && scroll.bounds.intersects(rect)
            log.check(visible && label?.text == expected && (label?.bounds.height ?? 0) >= 250,
                      name, "visible completed reply", "visible=\(visible) length=\(label?.text?.count ?? -1) height=\(rect.height)")
        }
        // Queue only one transition. A busy main thread must never drain two
        // overdue room changes without letting SwiftUI commit in between.
        @MainActor func advance(_ stage: String, timeout: Double = 0.9,
                                ready: @escaping @MainActor () -> Bool,
                                action: @escaping @MainActor () -> Void) {
            let until = DispatchTime.now() + timeout
            @MainActor func poll() {
                let now = DispatchTime.now()
                if now >= deadline || now >= until {
                    let scene = window.windowScene?.activationState.rawValue ?? -1
                    log.trace("timeout \(stage)")
                    log.check(false, stage, "foreground scene and committed UI before deadline",
                              "scene=\(scene) room=\(state.room) editor=\(editor.text?.count ?? -1) draft=\(state.text.count) " +
                              "reply=\(conversation.rendered?.window === window) height=\(scroll.contentSize.height) gap=\(bottomGap())")
                    log.done()
                } else if window.windowScene?.activationState == .foregroundActive && ready() {
                    log.trace(stage)
                    action()
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { poll() }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { poll() }
        }
        @MainActor func replyVisible() -> Bool {
            guard let label = conversation.rendered, label.window === window else { return false }
            return label.text == expected && label.bounds.height >= 250 &&
                label.convert(label.bounds, to: scroll).intersects(scroll.bounds) &&
                scroll.contentSize.height > originalHeight + 260 && abs(bottomGap()) < 3
        }
        @MainActor func restored() {
            log.check(state.room == 1 && state.text == draft && editor.text == draft &&
                      state.drafts[2] == other && state.completed == 1,
                      "restore", "both drafts and one send",
                      "room=\(state.room) drafts=\(state.drafts.count) editor=\(editor.text?.count ?? -1)")
            displayed("restoredReply")
            tail("restoredEnd", scroll.contentSize.height > originalHeight + 260)
            _ = editor.resignFirstResponder()
            advance("resigned", ready: { !editor.isFirstResponder && !state.editing }) {
                log.check(!editor.isFirstResponder && !state.editing, "blur", "focus released", "editing=\(state.editing)")
                log.done()
            }
        }
        @MainActor func returnToFirst() {
            log.check(editor.text == other && state.text == other && send.isEnabled, "otherDraft", "second draft", "length=\(state.text.count)")
            state.select(1)
            advance("roomOneRendered", ready: { editor.text == draft && replyVisible() }, action: restored)
        }
        @MainActor func fillSecond() {
            log.check(state.room == 2 && editor.text?.isEmpty == true && state.text.isEmpty && !send.isEnabled &&
                      conversation.rendered?.window == nil && abs(scroll.contentSize.height - originalHeight) < 2,
                      "otherEmpty", "no reply or draft from first room", "length=\(editor.text?.count ?? -1)")
            editor.insertText(other)
            advance("secondInput", ready: { editor.text == other && send.isEnabled }, action: returnToFirst)
        }
        @MainActor func switchRooms() {
            log.check(state.text == draft && editor.text == draft, "newDraft", "unsent text retained", "length=\(state.text.count)")
            tail("dismiss", abs(viewport - scroll.bounds.height) < 2)
            state.select(2)
            advance("roomTwoRendered", ready: {
                editor.text?.isEmpty == true && !send.isEnabled && conversation.rendered?.window == nil &&
                    abs(scroll.contentSize.height - originalHeight) < 2
            }, action: fillSecond)
        }
        @MainActor func complete() {
            log.check(state.completed == 1 && state.pending == nil && conversation.reply == expected &&
                      conversation.updates >= 4 && !send.isEnabled, "complete", "single local completion and multiple renders",
                      "commits=\(state.completed) renders=\(conversation.updates) count=\(conversation.count)")
            displayed("reply")
            tail("growth", scroll.contentSize.height > originalHeight + 260)
            _ = editor.becomeFirstResponder()
            editor.insertText(draft)
            state.lift = 0
            advance("draftRendered", ready: {
                editor.text == draft && abs(viewport - scroll.bounds.height) < 2 && abs(bottomGap()) < 3
            }, action: switchRooms)
        }
        @MainActor func progress() {
            log.check(state.pending?.text == question && conversation.sent == question && editor.text?.isEmpty == true &&
                      send.currentTitle == "Stop", "pending", "submitted once and cleared", "pending=\(state.pending != nil)")
            let partial = conversation.rendered?.text ?? ""
            log.check(!partial.isEmpty && partial.count < expected.count && expected.hasPrefix(partial),
                      "progress", "rendered partial reply", "length=\(partial.count)")
            advance("replyRendered", timeout: 2.75, ready: {
                state.pending == nil && editor.isEditable && !send.isEnabled && replyVisible()
            }, action: complete)
        }
        log.afterInitialLayout(in: window) {
            tail("history", originalHeight > 2000)
            _ = editor.becomeFirstResponder()
            editor.insertText(question)
            state.lift = 96
            advance("inputRendered", ready: {
                editor.isFirstResponder && send.isEnabled && abs(viewport - scroll.bounds.height - 96) < 2 && abs(bottomGap()) < 3
            }) {
                log.check(editor.isFirstResponder && state.text == question && editor.text == question && send.isEnabled,
                          "input", "editable draft and enabled send", "focus=\(editor.isFirstResponder) length=\(state.text.count)")
                tail("keyboard", abs(viewport - scroll.bounds.height - 96) < 2)
                send.performPrimaryAction()
                advance("replyStarted", ready: {
                    send.currentTitle == "Stop" && conversation.rendered?.window === window &&
                        (conversation.rendered?.text?.isEmpty == false)
                }, action: progress)
            }
        }
    }
}

// Calling the newer API from an annotated C entry on 16 exercises the shim's
// UIControl.performPrimaryAction implementation with real target/action dispatch.
@available(iOS 17.4, *)
@MainActor @_cdecl("cc_selftest_composer")
public func ccSelftestComposer() {
    let log = CCRoundLog("composer", afterHost: true), state = CCComposerDrafts()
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
        // Keep the same interval, but give each action its own render turn
        // even when several absolute deadlines would expire together.
        @MainActor func run(_ i: Int) {
            guard !window.isHidden, i < steps.count else { return }
            log.trace("composer step=\(i)")
            steps[i]()
            if i + 1 < steps.count {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.37) { run(i + 1) }
            }
        }
        run(0)
    }
}
#endif
