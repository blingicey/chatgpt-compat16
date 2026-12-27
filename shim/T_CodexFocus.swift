#if targetEnvironment(simulator)
import UIKit
import CoreFoundation
import SwiftUI
import Combine
import Observation

// Replica of the Codex composer focus chain, built from this library's own answers to the iOS 17 calls the
// app makes: an Observable model whose setter skips equal values, a Binding(get:set:) over it handed down
// four view levels, onChange(of:initial:), LazyState, animation(_:body:), transaction(_:body:),
// onScrollPhaseChange, a scenePhase read, and a UITextView representable that asks for first responder
// once, asynchronously, from updateUIView.
//
// The test runs the closure the placeholder's tap gesture would run (no touch is synthesized) and then
// requires: updateUIView ran again and read isFocused == true, becomeFirstResponder was called and returned
// true, the text view is first responder, and nothing cleared the flag again.
//
// Variants, each on a newly mounted screen in a key window:
//   first   first write on a fresh screen (the first forced update of its attributes)
//   second  a new screen instance over the same model (the user enters the screen again)
//   hold    the write happens while the bridge is holding a refresh back after an expensive render
//   noise   an unrelated property of the same model is written every few milliseconds
//   cached  construct the binding outside body, repeat the tap, then deliberately end composition
// CC_OBS_BACKPRESSURE=0 and CC_OBS_ONCE=0 (simulator only) repeat all of them with those paths off.
//
// What is modelled on the app and what is assumed is marked [app] / [assumed] below.

private func cfNow() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
// Refreshes held, time held (ns), renders timed, last render (ns), enabled, first forces, of those evaluated once.
private func cfPressure() -> [UInt] {
    var values = [UInt](repeating: 0, count: 8)
    if let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_pressure") {
        unsafeBitCast(p, to: (@convention(c) (UnsafeMutablePointer<UInt>) -> Void).self)(&values)
    }
    return values
}
// A refresh is being held right now, back-pressure enabled, single evaluation of the first forced update enabled.
private func cfBridge() -> [UInt] {
    var values: [UInt] = [0, 9, 9, 0]
    if let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_focus") {
        unsafeBitCast(p, to: (@convention(c) (UnsafeMutablePointer<UInt>) -> Void).self)(&values)
    }
    return values
}

// Index the diagnostic lines around the actual focus setter. Older Swift
// runtimes describe all Bool key paths on this model with the same type.
private func cfFocusWrites() -> Int {
    guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "gptc_test_focus_used") else { return -1 }
    let count = unsafeBitCast(p, to: (@convention(c) (UnsafePointer<CChar>) -> UInt32).self)
    return "write".withCString { Int(count($0)) }
}

private final class CFKeyboard {
    var willShow = 0, didShow = 0
    var height: CGFloat = 0
}

private final class CFProbe {
    let name: String
    private let born = cfNow()
    var writeAt: UInt64 = 0
    private var events: [String] = []
    private var printed = 0
    var counts: [String: Int] = [:]
    var tap: (() -> Void)?
    var physicalTap: (() -> Void)?
    var touchActions = 0
    var readyAt: UInt64 = 0
    var down = 0, up = 0
    var downMS = -1.0, actionMS = -1.0
    var hitCompact = false
    weak var textView: CFTextView?
    var cost: UInt32 = 0                    // microseconds the slow sibling's body takes
    var updates = 0, updatesAfterWrite = 0, scheduled = 0, asyncRuns = 0
    var focusedUpdateMS = -1.0              // first updateUIView after the write that read isFocused == true
    var becomeCalls = 0, becomeTrue = 0, becomeMS = -1.0, resignCalls = 0
    var began = 0, ended = 0
    var focusFires = 0                      // calls of the onChange(of: focus, initial: true) action
    var clears: [String] = []               // onChange actions that wrote focus = false
    var writes: [String] = []               // writes of the model's flag
    var focusLines: [Int] = []             // zero-based write diagnostics for this setter only
    var keyboardPresented = false

    init(_ name: String) { self.name = name }
    var ms: Double { Double(cfNow() &- (writeAt != 0 ? writeAt : born)) / 1e6 }
    func note(_ text: String) {
        let line = "\(writeAt != 0 ? "w+" : "m+")\(String(format: "%.1f", ms)) \(text)"
        if events.count < 90 { events.append(line) }
        if printed < 400 {
            printed += 1
            fputs("[GPTCompat16][selftest:codexfocus] \(name) \(line)\n", stderr)
        }
    }
    func count(_ key: String) { counts[key, default: 0] += 1 }
    var bodies: String { counts.keys.sorted().map { "\($0)=\(counts[$0] ?? 0)" }.joined(separator: ",") }
    var timeline: String { events.suffix(48).joined(separator: " | ") }
}

// Only the isolated keyboard fixture uses this window. Observe the initial
// touch before UIKit delivers it. Do not dispatch a touch or request focus.
private final class CFEntryWindow: UIWindow {
    weak var inputProbe: CFProbe?
    override func sendEvent(_ event: UIEvent) {
        if let p = inputProbe, event.type == .touches {
            for touch in event.allTouches ?? [] where touch.window === self {
                if touch.phase == .began {
                    p.down += 1
                    let point = touch.location(in: self)
                    p.hitCompact = bounds.inset(by: safeAreaInsets).suffixRow.contains(point)
                        && touch.view != nil && touch.view !== self
                    if p.readyAt != 0 { p.downMS = Double(cfNow() &- p.readyAt) / 1e6 }
                    p.note("touch began inRow=\(p.hitCompact)")
                } else if touch.phase == .ended {
                    p.up += 1
                    p.note("touch ended")
                }
            }
        }
        super.sendEvent(event)
    }
}
private extension CGRect {
    var suffixRow: CGRect { CGRect(x: minX, y: maxY - 44, width: width, height: 44) }
}

// [app] CodexHomeComposerViewModel: an Observable class; the setter of chatFieldIsFocused stores an equal
// value without withMutation.
@available(iOS 17.0, *)
private final class CFModel: Observable {
    let reg = ObservationRegistrar()
    var probe: CFProbe?
    private let lock = NSLock()
    private var _chatFieldIsFocused = false
    private var _isComposing = false
    private var _hasDraftProgress = false
    private var _realtimeVoice: AnyObject?
    private var _focusRequestID: UUID?
    private var _noise = 0
    private var _slow = 0

    var chatFieldIsFocused: Bool {
        get { reg.access(self, keyPath: \.chatFieldIsFocused); return _chatFieldIsFocused }
        set {
            guard _chatFieldIsFocused != newValue else {
                _chatFieldIsFocused = newValue
                probe?.writes.append("\(newValue):same")
                probe?.note("model focus=\(newValue) unchanged, nobody notified")
                return
            }
            probe?.writes.append("\(newValue):notified")
            probe?.note("model focus=\(newValue) withMutation")
            let before = probe?.name == "cached" ? cfFocusWrites() : nil
            reg.withMutation(of: self, keyPath: \.chatFieldIsFocused) { _chatFieldIsFocused = newValue }
            if let before { probe?.focusLines.append(cfFocusWrites() == before + 1 ? before : -1) }
        }
    }
    var isComposing: Bool {
        get { reg.access(self, keyPath: \.isComposing); return _isComposing }
        set {
            guard _isComposing != newValue else { _isComposing = newValue; return }
            reg.withMutation(of: self, keyPath: \.isComposing) { _isComposing = newValue }
        }
    }
    var hasDraftProgress: Bool {
        get { reg.access(self, keyPath: \.hasDraftProgress); return _hasDraftProgress }
        set { reg.withMutation(of: self, keyPath: \.hasDraftProgress) { _hasDraftProgress = newValue } }
    }
    var realtimeVoice: AnyObject? {
        get { reg.access(self, keyPath: \.realtimeVoice); return _realtimeVoice }
        set { reg.withMutation(of: self, keyPath: \.realtimeVoice) { _realtimeVoice = newValue } }
    }
    var focusRequestID: UUID? {
        get { reg.access(self, keyPath: \.focusRequestID); return _focusRequestID }
        set { reg.withMutation(of: self, keyPath: \.focusRequestID) { _focusRequestID = newValue } }
    }
    var noise: Int {
        get { reg.access(self, keyPath: \.noise); lock.lock(); defer { lock.unlock() }; return _noise }
        set { reg.withMutation(of: self, keyPath: \.noise) { lock.lock(); _noise = newValue; lock.unlock() } }
    }
    var slow: Int {
        get { reg.access(self, keyPath: \.slow); lock.lock(); defer { lock.unlock() }; return _slow }
        set { reg.withMutation(of: self, keyPath: \.slow) { lock.lock(); _slow = newValue; lock.unlock() } }
    }
    func bumpNoise() { reg.withMutation(of: self, keyPath: \.noise) { lock.lock(); _noise &+= 1; lock.unlock() } }
    func bumpSlow() { reg.withMutation(of: self, keyPath: \.slow) { lock.lock(); _slow &+= 1; lock.unlock() } }
    // For the test itself: no read is registered.
    var focusNow: Bool { _chatFieldIsFocused }
}

// [app] __Key_allowsCodexRemoteComposerFocus, default true.
private struct CFAllowsFocusKey: EnvironmentKey {
    static let defaultValue = true
}
private extension EnvironmentValues {
    var cfAllowsFocus: Bool {
        get { self[CFAllowsFocusKey.self] }
        set { self[CFAllowsFocusKey.self] = newValue }
    }
}

// The closure parameter type selects this library's implementation. cfOnChange is not marked iOS 17, so the
// SDK's onChange(of:initial:) is not a candidate in it and the call is this library's.
private extension View {
    func cfOnChange<V: Equatable>(of value: V, initial: Bool, _ action: @escaping (V, V) -> Void) -> some View {
        onChange(of: value, initial: initial, action)
    }
    func cfAnimation<V: View>(_ animation: Animation?,
                              @ViewBuilder body: (CCPlaceholderContentView<Self>) -> V) -> some View {
        self.animation(animation, body: body)
    }
    func cfTransaction<V: View>(_ transform: @escaping (inout SwiftUI.Transaction) -> Void,
                                @ViewBuilder body: (CCPlaceholderContentView<Self>) -> V) -> some View {
        self.transaction(transform, body: body)
    }
}

private final class CFTextView: UITextView {
    var probe: CFProbe?
    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if let p = probe {
            p.becomeCalls += 1
            if ok {
                p.becomeTrue += 1
                if p.becomeMS < 0 { p.becomeMS = p.ms }
            }
            p.note("becomeFirstResponder -> \(ok) inWindow=\(window != nil) keyWindow=\(window?.isKeyWindow ?? false) isFirstResponder=\(isFirstResponder)")
        }
        return ok
    }
    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if let p = probe {
            p.resignCalls += 1
            p.note("resignFirstResponder -> \(ok)")
        }
        return ok
    }
}

// [app] CodexRemoteComposerTextView: four bindings; updateUIView compares isFocused with isFirstResponder
// and schedules one main-queue block; the block asks for first responder once and ignores the result.
private struct CFComposerTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    @Binding var textSelection: NSRange?
    @Binding var showsFullscreenButton: Bool
    let probe: CFProbe

    final class Coordinator: NSObject, UITextViewDelegate {
        var allowsFocus = true
        var isFocused: Binding<Bool>
        var text: Binding<String>
        let probe: CFProbe
        init(isFocused: Binding<Bool>, text: Binding<String>, probe: CFProbe) {
            self.isFocused = isFocused
            self.text = text
            self.probe = probe
            super.init()
        }
        func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
            probe.note("textViewShouldBeginEditing -> \(allowsFocus)")
            return allowsFocus
        }
        func textViewDidBeginEditing(_ textView: UITextView) {
            probe.began += 1
            probe.note("textViewDidBeginEditing: isFocused = true")
            isFocused.wrappedValue = true
        }
        func textViewDidEndEditing(_ textView: UITextView) {
            probe.ended += 1
            probe.note("textViewDidEndEditing: isFocused = false")
            isFocused.wrappedValue = false
        }
        func textViewDidChange(_ textView: UITextView) {
            text.wrappedValue = textView.text ?? ""
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isFocused: $isFocused, text: $text, probe: probe)
    }
    func makeUIView(context: Context) -> CFTextView {
        let view = CFTextView()
        view.probe = probe
        view.font = .systemFont(ofSize: 16)
        view.isScrollEnabled = false
        view.autocorrectionType = .no
        view.delegate = context.coordinator
        probe.textView = view
        probe.note("makeUIView")
        return view
    }
    func updateUIView(_ view: CFTextView, context: Context) {
        let coordinator = context.coordinator
        let allows = context.environment.cfAllowsFocus
        coordinator.allowsFocus = allows
        coordinator.isFocused = $isFocused
        coordinator.text = $text
        if view.markedTextRange == nil && view.text != text { view.text = text }
        let wanted = isFocused, first = view.isFirstResponder
        probe.updates += 1
        if probe.writeAt != 0 {
            probe.updatesAfterWrite += 1
            if wanted && probe.focusedUpdateMS < 0 { probe.focusedUpdateMS = probe.ms }
        }
        let needed = wanted != first || (wanted && !allows)
        probe.note("updateUIView #\(probe.updates) isFocused=\(wanted) isFirstResponder=\(first) allowsFocus=\(allows) schedules=\(needed)")
        guard needed else { return }
        probe.scheduled += 1
        let p = self.probe
        DispatchQueue.main.async { [weak coordinator] in
            guard let coordinator = coordinator else { return }
            p.asyncRuns += 1
            let allows = coordinator.allowsFocus, wanted = coordinator.isFocused.wrappedValue
            p.note("focus block allowsFocus=\(allows) isFocused=\(wanted) isFirstResponder=\(view.isFirstResponder)")
            if allows && wanted {
                if !view.isFirstResponder { _ = view.becomeFirstResponder() }
            } else {
                if view.isFirstResponder { _ = view.resignFirstResponder() }
                if !allows && wanted { coordinator.isFocused.wrappedValue = false }
            }
        }
    }
}

// [app] ExpandedComposerField: passes the bindings on.
private struct CFExpandedField: View {
    let probe: CFProbe
    @Binding var text: String
    @Binding var isFocused: Bool
    @Binding var textSelection: NSRange?
    @Binding var showsFullscreenButton: Bool
    var body: some View {
        probe.count("expanded")
        return CFComposerTextView(text: $text, isFocused: $isFocused, textSelection: $textSelection,
                                  showsFullscreenButton: $showsFullscreenButton, probe: probe)
            // 3118fb8: IDView<ComposerTextView, ObjectIdentifier?>. Assume
            // stable identity for the lifetime of this screen.
            .id(Optional(ObjectIdentifier(probe)))
            .overlay(alignment: .topLeading) {
                if text.isEmpty { Text("Ask Codex").allowsHitTesting(false) }
            }
            .lineLimit(1...6)
            .frame(minHeight: 36)
    }
}

// [app] PersistentComposerFieldRow: the expanded content is always mounted; only height, clip and opacity
// change. animation(_:body:) and transaction(_:body:) are this library's.
private struct CFPersistentRow<Expanded: View>: View {
    let probe: CFProbe
    let isCompact: Bool
    let isFocused: Bool
    let compactHeight: CGFloat
    let expandedContent: Expanded
    var body: some View {
        probe.count("row")
        let compact = isCompact
        return expandedContent
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: compact ? compactHeight : nil, alignment: .top)
            .cfAnimation(.default) { $0.clipped() }
            .cfTransaction({ $0.animation = nil }) { $0.opacity(compact ? 0 : 1) }
            .accessibilityHidden(compact)
    }
}

// [app] CodexRemoteCompactComposerField: a Text with onTapGesture; requestFocus sets isFocused = true.
private struct CFCompactField: View {
    let probe: CFProbe
    let requestFocus: () -> Void
    var body: some View {
        probe.count("compact")
        probe.tap = requestFocus            // what the tap gesture below runs
        let action = requestFocus
        return Text(verbatim: "Ask Codex")
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .onTapGesture {
                probe.touchActions += 1
                if let run = probe.physicalTap { run() }
                else { action() }
            }
            .accessibilityIdentifier("cc_compact")
    }
}

// [app] CodexRemoteMessageInputView: isFocused binding from the parent, allowsFocus and scenePhase from the
// environment, LazyState fields, three onChange(of:initial:).
// [assumed] what the second onChange observes; what the scenePhase action does (here: nothing).
private struct CFMessageInput: View {
    let probe: CFProbe
    let focusRequestID: UUID?
    @Binding var isFocused: Bool
    @Environment(\.cfAllowsFocus) private var allowsFocus
    @Environment(\.scenePhase) private var scenePhase
    @CCLazyState var text: String
    @CCLazyState var textSelection: NSRange?
    @CCLazyState var showsFullscreenButton: Bool
    @CCLazyState var shouldRestoreFocusAfterFullscreenSubmission: Bool

    init(probe: CFProbe, focusRequestID: UUID?, isFocused: Binding<Bool>) {
        self.probe = probe
        self.focusRequestID = focusRequestID
        _isFocused = isFocused
        _text = CCLazyState(wrappedValue: "")
        _textSelection = CCLazyState<NSRange?>(wrappedValue: nil)
        _showsFullscreenButton = CCLazyState(wrappedValue: false)
        _shouldRestoreFocusAfterFullscreenSubmission = CCLazyState(wrappedValue: false)
    }
    var body: some View {
        self.probe.count("input")
        let probe = self.probe
        let focused = isFocused, allows = allowsFocus, phase = scenePhase
        let focus = $isFocused
        let requestFocus: () -> Void = { self.isFocused = true }
        return ZStack(alignment: .leading) {
            CFPersistentRow(probe: probe, isCompact: !focused, isFocused: focused, compactHeight: 44,
                            expandedContent: CFExpandedField(probe: probe, text: $text, isFocused: focus,
                                                             textSelection: $textSelection,
                                                             showsFullscreenButton: $showsFullscreenButton))
            if !focused { CFCompactField(probe: probe, requestFocus: requestFocus) }
        }
        .cfOnChange(of: focusRequestID, initial: false) { (_: UUID?, new: UUID?) in
            probe.note("onChange(focusRequestID) new=\(new != nil)")
            if new != nil { focus.wrappedValue = true }
        }
        .cfOnChange(of: allows, initial: false) { (_: Bool, new: Bool) in
            probe.note("onChange(allowsFocus) new=\(new)")
        }
        .cfOnChange(of: phase, initial: false) { (_: ScenePhase, new: ScenePhase) in
            probe.note("onChange(scenePhase) new=\(new)")
        }
    }
}

// [app] ThreadBottomBars.
@available(iOS 17.0, *)
private struct CFBottomBars: View {
    let model: CFModel
    let probe: CFProbe
    @Binding var chatFieldIsFocused: Bool
    var body: some View {
        probe.count("bars")
        return CFMessageInput(probe: probe, focusRequestID: model.focusRequestID, isFocused: $chatFieldIsFocused)
    }
}

@available(iOS 17.0, *)
private struct CFSlowSibling: View {
    let model: CFModel
    let probe: CFProbe
    var body: some View {
        let x = model.slow
        if probe.cost > 0 {
            usleep(probe.cost)
            probe.count("slow.expensive")
        }
        return Text(verbatim: "slow \(x)")
    }
}

@available(iOS 17.0, *)
private struct CFNoiseLabel: View {
    let model: CFModel
    let probe: CFProbe
    var body: some View {
        probe.count("noise")
        return Text(verbatim: "noise \(model.noise)")
    }
}

// [app] NewThreadScreen / CodexRemoteThreadView: externalChatFieldIsFocused and isComposing bindings, three
// LazyState flags, onAppear, two onReceive, onScrollPhaseChange, three onChange(of:initial:):
// The first two observe the bindings at 0x6c and 0x70 respectively (31b8e04 and 31b8eb0).
// [assumed] The third Bool computed near 31b9218 models a change in draft progress.
// The exact condition and the publishers (here: keyboard notices) are unknown.
@available(iOS 17.0, *)
private struct CFThreadScreen: View {
    let model: CFModel
    let probe: CFProbe
    let focusesComposerOnAppear = false
    @Binding var externalChatFieldIsFocused: Bool
    @Binding var isComposing: Bool
    @CCLazyState var isKeyboardDismissalScrollActive: Bool
    @CCLazyState var isAwaitingInteractiveKeyboardDismissal: Bool
    @CCLazyState var isKeyboardPresented: Bool

    init(model: CFModel, probe: CFProbe, externalChatFieldIsFocused: Binding<Bool>, isComposing: Binding<Bool>) {
        self.model = model
        self.probe = probe
        _externalChatFieldIsFocused = externalChatFieldIsFocused
        _isComposing = isComposing
        _isKeyboardDismissalScrollActive = CCLazyState(wrappedValue: false)
        _isAwaitingInteractiveKeyboardDismissal = CCLazyState(wrappedValue: false)
        _isKeyboardPresented = CCLazyState(wrappedValue: false)
    }
    var body: some View {
        self.probe.count("thread")
        let probe = self.probe, model = self.model
        let focusValue = externalChatFieldIsFocused
        let composing = isComposing
        let progress = model.hasDraftProgress
        let noise = model.noise                 // an unrelated property of the same model, read by this body
        return VStack(spacing: 0) {
            ScrollView {
                VStack {
                    Text(verbatim: "thread \(noise)")
                    CFNoiseLabel(model: model, probe: probe)
                    CFSlowSibling(model: model, probe: probe)
                }
            }
            .onScrollPhaseChange { (_: CCScrollPhase, new: CCScrollPhase) in
                probe.note("onScrollPhaseChange new=\(new)")
                if new == .interacting && self.isKeyboardPresented { self.isKeyboardDismissalScrollActive = true }
                if new == .idle { self.isKeyboardDismissalScrollActive = false }
            }
            CFBottomBars(model: model, probe: probe, chatFieldIsFocused: $externalChatFieldIsFocused)
        }
        .onAppear {
            probe.note("thread onAppear")
            if self.focusesComposerOnAppear { self.externalChatFieldIsFocused = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            probe.keyboardPresented = true
            self.isKeyboardPresented = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            probe.keyboardPresented = false
            if self.isKeyboardDismissalScrollActive { self.isAwaitingInteractiveKeyboardDismissal = false }
            self.isKeyboardPresented = false
        }
        .cfOnChange(of: focusValue, initial: true) { (old: Bool, new: Bool) in
            probe.focusFires += 1
            if !new && self.isAwaitingInteractiveKeyboardDismissal { return }
            probe.note("onChange(focus, initial) \(old)->\(new): isComposing = \(new)")
            self.isComposing = new
        }
        .cfOnChange(of: composing, initial: false) { (_: Bool, new: Bool) in
            probe.note("onChange(isComposing) new=\(new)")
            if !new {
                probe.clears.append("isComposing=false")
                self.externalChatFieldIsFocused = false
            }
        }
        .cfOnChange(of: progress, initial: false) { (_: Bool, new: Bool) in
            probe.note("onChange(hasDraftProgress) new=\(new)")
            if new {
                probe.clears.append("hasDraftProgress=true")
                self.externalChatFieldIsFocused = false
            }
        }
    }
}

// [app] The ChatGPTCodex screen: owns the model, builds the bindings with Binding(get:set:), and turns
// allowsFocus off while a realtime voice model exists.
@available(iOS 17.0, *)
private struct CFRoot: View {
    let model: CFModel
    let probe: CFProbe
    let cached: Binding<Bool>?
    var body: some View {
        self.probe.count("root")
        let model = self.model, probe = self.probe
        let voice = model.realtimeVoice
        let focus = cached ?? Binding<Bool>(get: { model.chatFieldIsFocused }, set: { model.chatFieldIsFocused = $0 })
        let composing = Binding<Bool>(get: { model.isComposing }, set: { model.isComposing = $0 })
        return ZStack {
            CFThreadScreen(model: model, probe: probe, externalChatFieldIsFocused: focus, isComposing: composing)
                .transformEnvironment(\.cfAllowsFocus) { value in
                    if voice != nil { value = false }
                }
            CCObsPumpView()
        }
    }
}

@available(iOS 17.0, *)
@MainActor private final class CFRunner {
    private let log: CCRoundLog
    private let scene: UIWindowScene
    private var localTap: Bool { log.name == "codexlocaltap" }
    private var external: Bool { log.name == "codextouch" || localTap }
    private var names: [String] { external ? ["cold", "reenter", "fromMain"] : ["first", "second", "hold", "noise", "cached"] }
    private var gate: UIWindow?
    private var waitingForEntry = false
    private var confirmed = false, judged = false
    private let keyboard = CFKeyboard()
    private var tokens: [NSObjectProtocol] = []
    private weak var previousKey: UIWindow?
    private var window: UIWindow?
    private var model = CFModel()
    private var probe = CFProbe("none")
    private var sources: [DispatchSourceTimer] = []
    private var index = 0
    private var name = ""
    private var stats0: [UInt] = []
    private var keys0 = (0, 0)
    private var flagAfterTap = false
    private var respondedMS = -1.0
    private var holdNote = ""
    private var finished = false

    init(_ log: CCRoundLog, _ scene: UIWindowScene) {
        self.log = log
        self.scene = scene
    }
    private func after(_ seconds: Double, _ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { body() }
    }
    private func text(_ value: Double) -> String { value < 0 ? "never" : String(format: "%.1f", value) }

    func start() {
        previousKey = scene.windows.first(where: { $0.isKeyWindow })
        let bridge = cfBridge()
        let env = ProcessInfo.processInfo.environment
        let bp = UInt(env["CC_OBS_BACKPRESSURE"] ?? "1") ?? 1
        let once = UInt(env["CC_OBS_ONCE"] ?? "1") ?? 1
        log.check(bridge[1] == bp && bridge[2] == once, "switches", "backpressure=\(bp) once=\(once)",
                  "backpressure=\(bridge[1]) once=\(bridge[2])")
        let keyboard = self.keyboard
        let bounds = scene.screen.bounds
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: nil) { _ in
            keyboard.willShow += 1
        })
        tokens.append(center.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: nil) { n in
            keyboard.didShow += 1
            let frame = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
            keyboard.height = bounds.intersection(frame).height
        })
        let deadline = external && !localTap ? 510.0 : 40.0
        after(deadline) {
            guard !self.finished else { return }
            self.log.check(false, "deadline", "all variants within \(deadline) s", "stopped in \(self.name): \(self.probe.timeline)")
            self.finish()
        }
        guard external else { run(0); return }
        if localTap { showGate(0); return }
        // Let the XCTest runner finish launching BEFORE mounting any compact
        // field. The simulator notifications only select screens. No model or
        // responder changes are made by this navigation handshake.
        let routes = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(routes, observer, { _, ref, _, _, _ in
            guard let ref else { return }
            let runner = Unmanaged<CFRunner>.fromOpaque(ref).takeUnretainedValue()
            DispatchQueue.main.async {
                guard !runner.finished, runner.waitingForEntry else { return }
                runner.waitingForEntry = false
                runner.run(runner.index)
            }
        }, "org.compat16.fixture.enter" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(routes, observer, { _, ref, _, _, _ in
            guard let ref else { return }
            let runner = Unmanaged<CFRunner>.fromOpaque(ref).takeUnretainedValue()
            DispatchQueue.main.async {
                guard !runner.finished, !runner.waitingForEntry else { return }
                runner.confirmed = true
                if runner.judged { runner.completeEntry() }
            }
        }, "org.compat16.fixture.leave" as CFString, nil, .deliverImmediately)
        showGate(0)
    }

    private func showGate(_ next: Int) {
        guard !finished else { return }
        guard next < names.count else { finish(); return }
        index = next
        confirmed = false
        judged = false
        let w = gate ?? UIWindow(windowScene: scene)
        let vc = UIViewController()
        let label = UILabel()
        label.text = ["Start", "Codex list", "Main"][next]
        label.accessibilityIdentifier = "cc_entry_\(next)"
        label.textAlignment = .center
        label.backgroundColor = .systemBackground
        vc.view = label
        w.rootViewController = vc
        gate = w
        w.makeKeyAndVisible()
        waitingForEntry = true
        if localTap {
            after(0.6) {
                self.waitingForEntry = false
                self.run(next)
            }
        }
        log.check(w.isKeyWindow && !w.isHidden, "\(names[next]).ready", "foreground gate", "index=\(next) key=\(w.isKeyWindow)")
    }

    private func completeEntry() {
        guard !finished, judged, confirmed else { return }
        judged = false
        let p = probe
        log.check(p.down == 1 && p.up == 1 && p.hitCompact && p.touchActions == 1 && p.resignCalls == 0 &&
                  p.keyboardPresented && p.textView?.isFirstResponder == true,
                  "\(name).delivery", "one touch, action, focus and keyboard retained",
                  "down=\(p.down) up=\(p.up) actions=\(p.touchActions) resign=\(p.resignCalls) keyboard=\(p.keyboardPresented)")
        teardown()
    }

    private func run(_ next: Int) {
        guard !finished else { return }
        guard next < names.count else { finish(); return }
        index = next
        name = names[next]
        if name != "second" && name != "reenter" { model = CFModel() }      // "second": the same model, a new screen
        probe = CFProbe(name)
        model.probe = probe
        respondedMS = -1
        flagAfterTap = false
        holdNote = ""
        stats0 = cfPressure()
        keys0 = (keyboard.willShow, keyboard.didShow)
        keyboard.height = 0
        let w = CFEntryWindow(windowScene: scene)
        if external { w.inputProbe = probe }
        if localTap { w.accessibilityIdentifier = "cc_fixture_codex_local" }
        w.windowLevel = .normal
        let m = model
        let cached = name == "cached" ? Binding(get: { m.chatFieldIsFocused }, set: { m.chatFieldIsFocused = $0 }) : nil
        w.rootViewController = UIHostingController(rootView: CFRoot(model: model, probe: probe, cached: cached))
        window = w
        w.makeKeyAndVisible()
        probe.note("window visible key=\(w.isKeyWindow)")
        if external {
            checkRow(w)
        } else {
            log.afterInitialLayout(in: w) {
                self.after(0.25) { self.baseline() }
            }
        }
    }

    private func checkRow(_ w: UIWindow) {
        guard !finished, w === window else { return }
        let p = probe
        let point = CGPoint(x: w.bounds.width * 0.1, y: w.bounds.height - 56)
        if w.isKeyWindow, scene.activationState == .foregroundActive,
           w.bounds.inset(by: w.safeAreaInsets).suffixRow.contains(point),
           let hit = w.hitTest(point, with: nil), hit !== w, hit.window === w,
           p.tap != nil, p.textView?.window === w, p.updates > 0 {
            p.readyAt = cfNow()
            p.note("row mounted and hit-testable")
            baseline()
        } else if p.ms > 6000 {
            log.check(false, "\(name).hit", "compact target", "unavailable")
            finish()
        } else {
            after(0.005) { self.checkRow(w) }
        }
    }

    private func baseline() {
        guard !finished else { return }
        let p = probe, view = p.textView
        let ok = view != nil && view?.window === window && window?.isKeyWindow == true && view?.isFirstResponder == false
            && p.updates >= 1 && p.tap != nil && !model.focusNow && p.focusFires == 1
        log.check(ok, "\(name).mounted",
                  "text view in the key window and not first responder, flag false, tap action captured, initial onChange ran once",
                  "textView=\(view != nil) inWindow=\(view?.window === window) key=\(window?.isKeyWindow ?? false) "
                  + "isFirstResponder=\(view?.isFirstResponder ?? false) updates=\(p.updates) tap=\(p.tap != nil) "
                  + "flag=\(model.focusNow) initialOnChange=\(p.focusFires) bodies=\(p.bodies)")
        guard p.tap != nil, view != nil else {
            log.check(false, "\(name).write", "a tap action to run", "none: \(p.timeline)")
            teardown()
            return
        }
        switch name {
        case "cold", "reenter", "fromMain":
            p.physicalTap = { [weak self, weak p] in
                guard let self, !self.finished, let p, p === self.probe, p.touchActions == 1 else { return }
                p.actionMS = Double(cfNow() &- p.readyAt) / 1e6
                self.fire()
            }
            if localTap {
                // The isolated host owns the optional touch source. Nothing
                // in this library can construct events or tap other windows.
                after(0.08) {
                    guard let w = self.window, self.probe === p, !self.finished,
                          let ptr = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "cc_fixture_tap_compact") else {
                        self.log.check(false, "\(p.name).local", "fixture event source", "unavailable")
                        self.finish()
                        return
                    }
                    let send = unsafeBitCast(ptr, to: (@convention(c) (UnsafeMutableRawPointer) -> Int32).self)
                    let rc = send(Unmanaged.passUnretained(w).toOpaque())
                    self.log.check(rc == 0, "\(p.name).local", "fixture sent touch", "status=\(rc)")
                    self.after(2) {
                        if self.probe === p && !self.finished && p.touchActions == 0 {
                            self.log.check(false, "\(p.name).action", "gesture delivery", "down=\(p.down) up=\(p.up)")
                            self.teardown()
                        }
                    }
                }
                return
            }
            p.note("waiting for XCTest tap")
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                CFNotificationName(rawValue: "org.compat16.fixture.hittable" as CFString), nil, nil, true)
        case "hold":
            p.cost = 25_000
            storm(slow: true)
            awaitHold(cfNow())
        case "noise":
            storm(slow: false)
            after(0.3) { self.fire() }
        default:
            fire()
        }
    }

    private func storm(slow: Bool) {
        let m = model
        let queue = DispatchQueue(label: "cc.codexfocus")
        let worker = DispatchSource.makeTimerSource(queue: queue), main = DispatchSource.makeTimerSource(queue: .main)
        worker.schedule(deadline: .now(), repeating: .milliseconds(3))
        main.schedule(deadline: .now(), repeating: .milliseconds(slow ? 7 : 4))
        if slow {
            worker.setEventHandler { m.bumpSlow() }
            main.setEventHandler { m.bumpSlow() }
        } else {
            worker.setEventHandler { m.bumpNoise() }
            main.setEventHandler { m.bumpNoise() }
        }
        worker.resume()
        main.resume()
        sources = [worker, main]
    }
    private func calm() {
        for s in sources { s.cancel() }
        sources = []
        probe.cost = 0
    }

    // Write at a moment when the bridge holds a refresh back.
    private func awaitHold(_ began: UInt64) {
        guard !finished else { return }
        let bridge = cfBridge(), waited = Double(cfNow() &- began) / 1e9
        if bridge[0] == 1 || (bridge[1] != 1 && waited > 0.4) || waited > 1.5 {
            let stats = cfPressure()
            holdNote = "holding_at_write=\(bridge[0]) backpressure=\(bridge[1]) waited_ms=\(Int(waited * 1000)) "
                + "held_before=\(stats[0] - stats0[0]) expensive_bodies=\(probe.counts["slow.expensive"] ?? 0)"
            fire()
            log.check(bridge[0] == 1 || bridge[1] != 1, "hold.engaged",
                      "a refresh was being held when the tap action ran (or back-pressure is off)", holdNote)
            return
        }
        after(0.002) { self.awaitHold(began) }
    }

    // The tap gesture's action, called from a main-queue block outside any view update.
    private func fire() {
        let p = probe
        p.writeAt = cfNow()
        p.note("tap action begins")
        p.tap?()
        if name == "cached" { p.tap?() }
        flagAfterTap = model.focusNow
        p.note("tap action returned flag=\(flagAfterTap)")
        poll()
    }

    private func poll() {
        guard !finished else { return }
        let p = probe
        if p.textView?.isFirstResponder == true {
            respondedMS = p.ms
            p.note("isFirstResponder observed")
            after(0.5) { self.awaitKeyboard() }
            return
        }
        if p.ms > 2000 {
            p.note("gave up waiting for first responder")
            judge()
            return
        }
        after(0.02) { self.poll() }
    }

    // Dismantling a window can itself finish the keyboard animation. Require
    // the notification and a visible end frame while the input is still mounted.
    private func awaitKeyboard() {
        guard !finished else { return }
        if keyboard.didShow > keys0.1 || probe.ms - respondedMS >= 3000 {
            judge()
        } else { after(0.05) { self.awaitKeyboard() } }
    }

    private func judge() {
        guard !finished else { return }
        let p = probe, view = p.textView
        let first = view?.isFirstResponder == true, flag = model.focusNow
        let stats = cfPressure()
        calm()
        log.check(flagAfterTap && p.writes.first == "true:notified", "\(name).write",
                  "the tap action set the flag and the registrar was told", "flag=\(flagAfterTap) writes=\(p.writes)")
        log.check(p.focusedUpdateMS >= 0, "\(name).update", "updateUIView ran after the write and read isFocused=true",
                  "after_ms=\(text(p.focusedUpdateMS)) updates_after_write=\(p.updatesAfterWrite) scheduled=\(p.scheduled) "
                  + "blocks_run=\(p.asyncRuns) bodies=\(p.bodies)")
        log.check(p.becomeCalls == 1 && p.becomeTrue == 1, "\(name).become", "one successful becomeFirstResponder",
                  "calls=\(p.becomeCalls) true=\(p.becomeTrue) after_ms=\(text(p.becomeMS))")
        log.check(respondedMS >= 0 && p.began >= 1, "\(name).responder", "first responder within 2 s, editing began",
                  "after_ms=\(text(respondedMS)) didBegin=\(p.began)" + (respondedMS >= 0 ? "" : " timeline: \(p.timeline)"))
        let kept = first && flag && model.isComposing && p.focusFires == 2 && p.clears.isEmpty && p.resignCalls == 0 && p.ended == 0
        log.check(kept, "\(name).kept", "0.5 s later still first responder, flag true, nothing cleared it",
                  "isFirstResponder=\(first) flag=\(flag) cleared_by=\(p.clears) resign=\(p.resignCalls) didEnd=\(p.ended) "
                  + "onChange(focus)=\(p.focusFires) writes=\(p.writes)" + (kept ? "" : " timeline: \(p.timeline)"))
        log.check(keyboard.willShow > keys0.0 && keyboard.didShow > keys0.1 && keyboard.height > 0 && p.keyboardPresented,
                  "\(name).keyboard", "visible keyboard frame and didShow before teardown",
                  "willShow=\(keyboard.willShow - keys0.0) didShow=\(keyboard.didShow - keys0.1) height=\(keyboard.height) screenSawKeyboard=\(p.keyboardPresented)")
        log.check(true, "\(name).bridge", "informational",
                  "first_forces=\(stats[5] - stats0[5]) evaluated_once=\(stats[6] - stats0[6]) held=\(stats[0] - stats0[0]) "
                  + "held_ms=\((stats[1] - stats0[1]) / 1_000_000) renders_timed=\(stats[2] - stats0[2]) "
                  + (holdNote.isEmpty ? "" : holdNote + " ") + "timeline: \(p.timeline)")
        if external {
            log.check(p.downMS >= 0 && p.downMS <= 500 && p.actionMS >= p.downMS && p.hitCompact,
                      "\(name).early", "first touch within 500 ms of hit-testable row",
                      "down_ms=\(text(p.downMS)) action_ms=\(text(p.actionMS)) inRow=\(p.hitCompact)")
            judged = true
            if localTap { confirmed = true }
            if confirmed { completeEntry() }
        } else if name == "cached" {
            log.check(p.writes.prefix(2).elementsEqual(["true:notified", "true:same"]), "cached.repeat",
                      "only the first tap notified", "\(p.writes)")
            // Positive control for the diagnostic: a known clear from the *second*
            // onChange after the user-requested focus has already been tested.
            model.isComposing = false
            after(0.8) {
                let path = NSHomeDirectory() + "/Documents/GPTCompat16.log"
                let report = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
                // Only accept an unnamed diagnostic when the runtime itself
                // returns a key path type. An isComposing write can have
                // exactly the same text, so require one synchronous line
                // per focus mutation in tap / deliberate clear order.
                let key: KeyPath<CFModel, Bool> = \CFModel.chatFieldIsFocused
                let desc = String(describing: key)
                let typeOnly = !desc.hasPrefix("\\") && desc.contains("KeyPath<") && desc.hasSuffix(">")
                let field = typeOnly ? "composerBoolUnknown" : "chatFieldIsFocused"
                let writes = report.components(separatedBy: "\n").filter {
                    $0.contains(" M focus: #") && $0.contains(" write=")
                }
                let lines = p.focusLines.map { writes.indices.contains($0) ? writes[$0] : "" }
                let outside = lines.count == 2 && lines[0].hasSuffix("write=\(field) source=other readers=1")
                let inside = lines.count == 2 && lines[1].hasSuffix("write=\(field) source=onChange readers=1")
                self.log.check(!self.model.focusNow && p.textView?.isFirstResponder == false && p.ended == 1
                               && p.clears == ["isComposing=false"], "cached.dismiss",
                               "one deliberate focus clear", "clears=\(p.clears) ended=\(p.ended) writes=\(p.writes)")
                self.log.check(outside && inside, "cached.source", "tap and synchronous onChange distinguished",
                               "external=\(outside) onChange=\(inside) field=\(field) indices=\(p.focusLines)")
                self.teardown()
            }
        } else { teardown() }
    }

    private func teardown() {
        calm()
        let p = probe, left = name
        p.tap = nil
        p.note("teardown")
        if let w = window {
            w.isHidden = true
            w.rootViewController = nil
            w.windowScene = nil
        }
        window = nil
        if external {
            gate?.makeKey()
            after(0.6) {
                guard !self.finished else { return }
                self.log.check(!self.model.focusNow && p.ended == 1, "\(left).left",
                               "responder released on exit", "flag=\(self.model.focusNow) ended=\(p.ended)")
                self.showGate(self.index + 1)
            }
            return
        }
        previousKey?.makeKey()
        after(0.35) {
            if left == "first" {
                // The same model is used again: leaving the screen has to end editing and clear the flag.
                let flag = self.model.focusNow
                self.log.check(!flag, "first.left", "leaving the screen ended editing and cleared the flag",
                               "flag=\(flag) didEnd=\(p.ended) resign=\(p.resignCalls) writes=\(p.writes)")
                if flag { self.model.chatFieldIsFocused = false }
            }
            self.run(self.index + 1)
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        if external && !localTap {
            CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                                    Unmanaged.passUnretained(self).toOpaque())
        }
        gate?.isHidden = true
        gate?.windowScene = nil
        gate = nil
        calm()
        probe.tap = nil
        model.probe = nil
        for t in tokens { NotificationCenter.default.removeObserver(t) }
        tokens = []
        if let w = window {
            w.isHidden = true
            w.rootViewController = nil
            w.windowScene = nil
        }
        window = nil
        previousKey?.makeKey()
        log.done()
    }
}

private var cfRunner: AnyObject?

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_codexlocaltap")
public func cc_selftest_codexlocaltap() { cfStart("codexlocaltap") }

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_codextouch")
public func cc_selftest_codextouch() { cfStart("codextouch") }

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_codexfocus")
public func cc_selftest_codexfocus() { cfStart("codexfocus") }

@available(iOS 17.0, *)
@MainActor private func cfStart(_ name: String) {
    // afterHost with no call to host(): CCRoundLog's 7.7 s deadline is not armed. This test has its own (40 s).
    let log = CCRoundLog(name, afterHost: true)
    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
        log.check(false, "scene", "UIWindowScene", "none")
        log.done()
        return
    }
    let runner = CFRunner(log, scene)
    cfRunner = runner
    runner.start()
}
#endif
