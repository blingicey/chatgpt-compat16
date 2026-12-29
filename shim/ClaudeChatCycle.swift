#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// The fixture runs beside the logged-out scene in its own non-key window.
// Only local values cross into the audited application leaf getters.
// The synthetic list, answer readback, composer and actions never touch
// a conversation store, account object, network client or user input.
@MainActor func ccStartClaudeChatCycle() {
    guard getenv("CC_SCENE_CYCLE") != nil,
          ["com.anthropic.claude", "org.compat16.resigned.claude"].contains(Bundle.main.bundleIdentifier ?? "") else { return }
    Task { @MainActor in await CCChatCycle().run() }
}

@MainActor private final class CCChatCycle: NSObject {
    let log = CCRoundLog("claudechat", afterHost: true)
    let draft = "Local draft"
    let pieces = ["alpha", " **beta**", " gamma"]
    let visible = ["alpha", "alpha beta", "alpha beta gamma"]
    var window: UIWindow?
    var rows = [Int:UILabel]()
    var update: ((Int) -> Void)?
    var appeared = Set<Int>()
    var renders = 0
    var generation = 0
    var taps = 0
    var background = false
    var active = false
    var held = false
    var lateReset = false
    weak var composer: CCChatControls?

    @objc func press() { taps += 1 }

    func ready(_ step: Int) -> Bool {
        guard let window, let controls = composer,
              controls.window === window, controls.attachment.isEnabled,
              controls.send.isEnabled == (step > 0),
              controls.editor.text == (step == 0 ? "" : draft),
              let first = rows[0], let second = rows[1], let prompt = rows[2],
              let reply = rows[3], [first,second,prompt,reply].allSatisfy({
                  $0.window === window && !$0.isHidden && $0.bounds.height > 0
              }), first.text == "Local 1", second.text == "Local 2", prompt.text == "Prompt",
              reply.text == visible[step],
              first.convert(first.bounds, to: window).midY < second.convert(second.bounds, to: window).midY,
              prompt.convert(prompt.bounds, to: window).midY < reply.convert(reply.bounds, to: window).midY,
              appeared.count == 7, update != nil else { return false }
        return true
    }

    @objc private func didBackground(_ note: Notification) {
        background = true
        held = ready(2) && taps == 1
    }
    @objc private func didActivate(_ note: Notification) { if background { active = true } }

    private func wait(_ attempts: Int, _ test: () -> Bool) async -> Bool {
        for _ in 0..<attempts {
            if test() { return true }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return test()
    }

    func run() async {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(didBackground(_:)),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(didActivate(_:)),
                           name: UIApplication.didBecomeActiveNotification, object: nil)
        defer {
            center.removeObserver(self)
            window?.isHidden = true
            window?.rootViewController = nil
            window?.windowScene = nil
            update = nil
            rows.removeAll()
            window = nil
            log.done()
        }
        guard let ws = UIApplication.shared.connectedScenes.compactMap({$0 as? UIWindowScene})
                .first(where: { $0.activationState == .foregroundActive }) else {
            log.check(false,"scene","active","missing")
            return
        }
        let w = UIWindow(windowScene: ws)
        window = w
        w.windowLevel = UIWindow.Level(rawValue: 0.25)
        let initial = CCChatSurface(probe: self)
        let host = UIHostingController(rootView: initial)
        w.rootViewController = host
        w.isHidden = false
        let mounted = await wait(40) { self.ready(0) }
        log.check(mounted, "mount", "ordered list, chat and empty composer",
                  "leaves=\(appeared.count) rows=\(rows.count) controls=\(composer != nil)")
        guard mounted else { return }
        for step in 1...2 {
            update?(step)
            let rendered = await wait(20) { self.ready(step) }
            log.check(rendered, "append.\(step)", "formatted text and draft", "updated=\(rendered)")
        }
        composer?.send.sendActions(for: .touchUpInside)
        log.check(taps == 1, "control", "one local event", "count=\(taps)")
        // Re-submit the same root. Both the accumulated reply and the draft
        // are held only in SwiftUI State, not in the external readback.
        let before = renders
        var stable = true
        for turn in 1...2 {
            host.rootView = initial
            update?(3)
            let changed = await wait(10) { self.generation == turn && self.ready(2) }
            stable = stable && changed
        }
        log.check(stable && ready(2) && !lateReset && renders >= before + 2,
                  "rerender", "stable state", "renders=\(renders) reset=\(lateReset)")
        let observed = await wait(700) { self.active }
        let restored = await wait(30) { self.ready(2) && !self.lateReset }
        log.check(observed && background && held && restored, "cycle",
                  "same draft, transcript, controls and rows",
                  "background=\(background) held=\(held) active=\(active) restored=\(restored)")
        update?(3)
        let resumed = await wait(25) { self.ready(2) && self.taps == 1 && self.generation == 3 }
        log.check(resumed && !lateReset, "resume", "reactive after activation",
                  "updates=\(renders) reset=\(lateReset)")
    }
}

@MainActor private struct CCChatSurface: View {
    let probe: CCChatCycle
    @State private var step = 0
    @State private var markdown = ""
    @State private var draft = ""
    @State private var generation = 0

    @MainActor private func leaf(_ index: Int, input: String = "") -> some View {
        Group {
            if let content = CCChatLeaves.body(Int32(index), input: input) {
                content.onAppear { probe.appeared.insert(index) }
            }
        }
    }
    private var rendered: String {
        let source = step == 0 ? probe.pieces[0] : markdown
        guard let value = try? AttributedString(markdown: source,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return "" }
        if step > 0 && !value.runs.contains(where: {
            $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
        }) { return "" }
        return String(value.characters)
    }
    var body: some View {
        probe.renders += 1
        if probe.taps > 0 && (step != 2 || draft != probe.draft) { probe.lateReset = true }
        return VStack(spacing: 4) {
            leaf(3).frame(height: 36)
            List(0..<2, id: \.self) { n in
                CCChatLine(probe: probe, index: n, value: "Local \(n+1)")
            }.listStyle(.plain).frame(height: 130)
            leaf(2).frame(height: 36)
            leaf(4).frame(height: 24)
            leaf(7, input: "Prompt").frame(height: 48)
            CCChatLine(probe: probe, index: 2, value: "Prompt").frame(height: 30)
            leaf(5).frame(height: 24)
            leaf(0, input: step == 0 ? probe.pieces[0] : markdown).frame(height: 64)
            CCChatLine(probe: probe, index: 3, value: rendered).frame(height: 30)
            leaf(1).frame(height: 42)
            CCChatEditor(probe: probe, draft: draft, generation: generation).frame(height: 54)
        }
        .padding()
        .onAppear {
            probe.update = { next in
                if next == 3 { generation += 1; return }
                if step == 0 {
                    markdown = probe.pieces[0]
                    draft = probe.draft
                }
                markdown += probe.pieces[next]
                step = next
            }
        }
    }
}

private struct CCChatLine: UIViewRepresentable {
    let probe: CCChatCycle
    let index: Int
    let value: String
    func makeUIView(context: Context) -> UILabel { UILabel() }
    func updateUIView(_ uiView: UILabel, context: Context) {
        probe.rows[index] = uiView
        uiView.text = value
    }
}

private final class CCChatControls: UIStackView {
    let attachment = UIButton(type: .system)
    let send = UIButton(type: .system)
    let editor = UITextView()
}
private struct CCChatEditor: UIViewRepresentable {
    let probe: CCChatCycle
    let draft: String
    let generation: Int
    func makeUIView(context: Context) -> CCChatControls {
        let c = CCChatControls()
        c.attachment.setTitle("+", for: .normal)
        c.send.setTitle("Local", for: .normal)
        c.editor.isEditable = false
        c.editor.isSelectable = false
        c.addArrangedSubview(c.attachment)
        c.addArrangedSubview(c.editor)
        c.addArrangedSubview(c.send)
        c.send.addTarget(probe, action: #selector(CCChatCycle.press), for: .touchUpInside)
        return c
    }
    func updateUIView(_ c: CCChatControls, context: Context) {
        probe.composer = c
        probe.generation = generation
        c.editor.text = draft
        c.send.isEnabled = !draft.isEmpty
    }
}
#endif
