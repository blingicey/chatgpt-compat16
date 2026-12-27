#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// All inputs and all UI belong to this simulator window. No pasteboard,
// conversation, network, dictation or shared application state is needed.
#if arch(arm64)
@_silgen_name("cc_test_create_editor") private func makeAppEditor() -> UnsafeMutableRawPointer?
@_silgen_name("cc_test_dictation_absent") private func noDictation(_ view: UnsafeMutableRawPointer) -> Int32
@_silgen_name("cc_test_editor_maximum") private func setEditorMaximum(_ view: UnsafeMutableRawPointer, _ height: Double) -> Int32
#endif

private let editorLimit: CGFloat = 200
private func points(_ x: CGFloat?) -> String {
    guard let x else { return "nil" }
    return String(format: "%.2f", Double(x))
}
private func box(_ r: CGRect) -> String {
    [r.minX, r.minY, r.width, r.height].map { points($0) }.joined(separator: ",")
}

@MainActor private final class LongDraft: NSObject, ObservableObject, UITextViewDelegate {
    @Published var revision = 0
    var editor: UITextView?
    var native = false
    var extended = false
    var useParent = false
    var keyboard: CGRect = .zero
    let measurements = LongMeasurements()
    @objc func didShow(_ n: Notification) {
        keyboard = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
    }
    @objc func didHide(_ n: Notification) { keyboard = .zero }
    func dictationAbsent(_ view: UITextView) -> Bool {
        #if arch(arm64)
        if native { return noDictation(Unmanaged.passUnretained(view).toOpaque()) == 1 }
        #endif
        return !native
    }
    weak var left: UIButton?
    weak var right: UIButton?
    weak var panel: UIView?
    var taps = [0, 0]
    var samples: [(width: CGFloat?, height: CGFloat?, answer: CGFloat?, detail: String)] = []
    func textViewDidChange(_ textView: UITextView) { revision += 1 }
}

private struct LongEditor: UIViewRepresentable {
    let draft: LongDraft
    let revision: Int
    func makeUIView(context: Context) -> UITextView {
        let v = draft.editor ?? UITextView()
        v.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        v.autocorrectionType = .no
        v.autocapitalizationType = .none
        v.spellCheckingType = .no
        if !draft.extended { v.inputView = UIView(frame: .zero) }
        v.backgroundColor = .secondarySystemBackground
        v.delegate = draft
        draft.editor = v
        return v
    }
    func updateUIView(_ v: UITextView, context: Context) {
        // Text and selection stay under UIKit's control during the edit.
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView v: UITextView, context: Context) -> CGSize? {
        // Record the proposals SwiftUI actually issued, before pixel rounding.
        // The cap is a fixture parameter, not an inference about the app.
        let w = proposal.width, h = proposal.height
        var raw: CGFloat?, answer: CGSize?
        if let w, w > 0, w.isFinite {
            let proposed = h ?? UIView.layoutFittingCompressedSize.height
            let fit = v.sizeThatFits(CGSize(width: w, height: proposed.isFinite ? proposed : .greatestFiniteMagnitude))
            raw = fit.height
            var height = draft.extended ? min(ceil(fit.height), editorLimit) : ceil(fit.height)
            if let h, h > 0, h.isFinite {
                height = draft.extended ? h : min(height, h)
            }
            answer = CGSize(width: w, height: height)
        }
        let detail = "\(points(w))x\(points(h)):\(points(raw))>\(points(answer?.height))"
        draft.samples.append((w, h, answer?.height, detail))
        return answer
    }
}

private struct LongButton: UIViewRepresentable {
    let draft: LongDraft
    let index: Int
    func makeUIView(context: Context) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(index == 0 ? "Add" : "Send", for: .normal)
        b.addAction(UIAction { [weak draft = self.draft, index = self.index] _ in
            draft?.taps[index] += 1
        }, for: .touchUpInside)
        if index == 0 { draft.left = b } else { draft.right = b }
        return b
    }
    func updateUIView(_ b: UIButton, context: Context) {}
}

private struct LongPanel: UIViewRepresentable {
    let draft: LongDraft
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .secondarySystemBackground
        v.isUserInteractionEnabled = false
        draft.panel = v
        return v
    }
    func updateUIView(_ v: UIView, context: Context) {}
}

// Inspect the SwiftUI LayoutSubview boundary separately from the UIKit result.
// Compare ideal-height placement with a second run that returns the natural
// parent answer. Explicit 0 and 600 pt probes never drive placement.
private final class LongMeasurements {
    private let lock = NSLock()
    private var values = Set<String>()
    func add(_ observation: String) {
        lock.lock()
        values.insert(observation)
        lock.unlock()
    }
    func take() -> String {
        lock.lock()
        defer { lock.unlock() }
        let result = values.sorted().joined(separator: "|")
        values.removeAll(keepingCapacity: true)
        return result
    }
}

private struct LongHeightSweep: Layout {
    let measurements: LongMeasurements
    let useParent: Bool
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let input = subviews[0]
        let width = proposal.width ?? 320
        let zero = input.sizeThatFits(ProposedViewSize(width: width, height: 0))
        let high = input.sizeThatFits(ProposedViewSize(width: width, height: 600))
        let ideal = input.sizeThatFits(ProposedViewSize(width: width, height: nil))
        let natural = input.sizeThatFits(proposal)
        measurements.add("\(points(proposal.height))>\(points(natural.height)),0>\(points(zero.height)),600>\(points(high.height)),nil>\(points(ideal.height))")
        return useParent ? natural : ideal
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

private struct LongScreen: View {
    @ObservedObject var draft: LongDraft
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                if draft.extended {
                    LongHeightSweep(measurements: draft.measurements, useParent: draft.useParent) { LongEditor(draft: draft, revision: draft.revision) }
                } else {
                    LongEditor(draft: draft, revision: draft.revision)
                        .frame(minHeight: 44, maxHeight: editorLimit)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 0) {
                    LongButton(draft: draft, index: 0).frame(width: 64, height: 44)
                    Spacer()
                    LongButton(draft: draft, index: 1).frame(width: 64, height: 44)
                }
            }
            .frame(width: 320)
            .background(LongPanel(draft: draft))
        }
        .padding(.bottom, draft.extended ? 8 : 100)
    }
}

@MainActor private final class LongRun {
    let log: CCRoundLog
    let draft = LongDraft()
    weak var previousKey: UIWindow?
    var expected = ""
    var first: CGFloat = 0
    var previous: CGFloat = 0
    var priorRevision = 0
    let cases = ["single", "grow", "wrap", "word", "paste", "delete"]

    init(extended: Bool, useParent: Bool = false) {
        let name = useParent ? "composerparent" : extended ? "composerhit" : "composerlong"
        log = CCRoundLog(name, afterHost: true, timeout: 32)
        draft.extended = extended
        draft.useParent = useParent
    }

    func start() {
        let host = Bundle.main.bundleIdentifier == "org.compat16.fixture"
        if !host {
            #if arch(arm64)
            if let offline = getenv("CC_SIM_OFFLINE"), String(cString: offline) == "1", let p = makeAppEditor() {
                draft.editor = Unmanaged<UITextView>.fromOpaque(p).takeRetainedValue()
                draft.native = true
                let height = draft.extended ? Double(editorLimit) : 0
                let applied = setEditorMaximum(p, height)
                log.check(applied == 1, "maximum", "app setter and optional readback", "heightOrNil=\(height) applied=\(applied)")
            }
            #endif
        }
        log.check(host || draft.native, "source", "known offline editor", "host=\(host) native=\(draft.native)")
        guard host || draft.native else { log.done(); return }
        if draft.extended {
            let center = NotificationCenter.default
            center.addObserver(draft, selector: #selector(LongDraft.didShow(_:)), name: UIResponder.keyboardDidShowNotification, object: nil)
            center.addObserver(draft, selector: #selector(LongDraft.didHide(_:)), name: UIResponder.keyboardDidHideNotification, object: nil)
        }
        guard let w = log.host(LongScreen(draft: draft)) else { return }
        previousKey = w.windowScene?.windows.first { $0.isKeyWindow && $0 !== w }
        w.windowLevel = UIWindow.Level(rawValue: 1)
        w.makeKeyAndVisible()
        log.afterInitialLayout(in: w) { [self] in
            guard let v = draft.editor, v.becomeFirstResponder() else {
                log.check(false, "focus", "focused editor", "unavailable")
                finish()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (draft.extended ? 1.3 : 0.1)) { [self] in step(0, w) }
        }
    }
    func finish() {
        NotificationCenter.default.removeObserver(draft)
        draft.editor?.resignFirstResponder()
        previousKey?.makeKey()
        log.done()
    }
    func step(_ index: Int, _ w: UIWindow) {
        guard !w.isHidden else { return }
        guard index < cases.count else { finish(); return }
        guard let v = draft.editor else {
            log.check(false, "editor", "mounted", "missing")
            finish()
            return
        }
        _ = draft.measurements.take()
        draft.samples.removeAll(keepingCapacity: true)
        priorRevision = draft.revision
        let name = cases[index]
        switch name {
        case "single":
            expected = "123"
            v.insertText(expected)
        case "grow", "wrap":
            let more = String(repeating: " abcd", count: index == 1 ? 17 : 32)
            expected += more
            v.insertText(more)
        case "word":
            v.selectedRange = NSRange(location: 0, length: expected.utf16.count)
            expected = String(repeating: "W", count: 540)
            v.insertText(expected)
        case "paste":
            v.selectedRange = NSRange(location: 0, length: expected.utf16.count)
            expected = (1...16).map { "\($0) " + String(repeating: "row ", count: 11) + "." }.joined(separator: "\n")
            v.paste(itemProviders: [NSItemProvider(object: expected as NSString)])
        default:
            let n = v.text.utf16.count
            expected = String(expected.prefix(3))
            if n > 3 {
                v.selectedRange = NSRange(location: 3, length: n - 3)
                v.deleteBackward()
            }
        }
        // Wait for commits and UIKit's selection scroll. No scrolling, resizing,
        // forced layout or retries based on any expected measurement.
        DispatchQueue.main.asyncAfter(deadline: .now() + (name == "paste" ? 1.6 : 0.85)) { [self] in
            guard !w.isHidden else { return }
            measure(name, w, v)
            step(index + 1, w)
        }
    }
    func hit(_ b: UIButton, _ w: UIWindow, _ panel: CGRect, _ index: Int) -> Bool {
        let r = b.convert(b.bounds, to: w)
        guard b.window === w, b.isEnabled, r.width >= 44, r.height >= 44,
              panel.insetBy(dx: -0.5, dy: -0.5).contains(r), w.safeAreaLayoutGuide.layoutFrame.contains(r) else { return false }
        for x in [r.minX + 2, r.midX, r.maxX - 2] {
            for y in [r.minY + 2, r.midY, r.maxY - 2] {
                guard let target = w.hitTest(CGPoint(x: x, y: y), with: nil),
                      target === b || target.isDescendant(of: b) else { return false }
            }
        }
        let n = draft.taps[index]
        b.sendActions(for: .touchUpInside)
        return draft.taps[index] == n + 1
    }
    func measure(_ name: String, _ w: UIWindow, _ v: UITextView) {
        guard let panel = draft.panel, let left = draft.left, let right = draft.right else {
            log.check(false, name, "complete composer", "missing controls")
            return
        }
        func rect(_ view: UIView) -> CGRect { view.convert(view.bounds, to: w) }
        let outer = rect(panel), frame = rect(v), a = rect(left), b = rect(right)
        let offset = v.contentOffset, content = v.contentSize
        let absent = draft.dictationAbsent(v)
        let identity = v.text == expected && draft.revision > priorRevision
        let end = v.endOfDocument
        let caret = v.caretRect(for: end)
        let last = v.position(from: end, offset: -1).flatMap { v.textRange(from: $0, to: end) }
        let tail = last.map { v.firstRect(for: $0) } ?? .zero
        let inset = v.adjustedContentInset
        // An adjusted inset changes the scrolling target. The actual clipping
        // rectangle is the view intersected with the on-screen composer. Check
        // both. Compare pixel edges so a one-point allowance at 3x includes a
        // difference of exactly three pixels even at fractional UIKit offsets.
        let clip = v.bounds.inset(by: inset)
        let scale = w.screen.scale
        func excessPixels(_ r: CGRect, _ bounds: CGRect) -> CGFloat {
            func px(_ n: CGFloat) -> CGFloat { (n * scale).rounded() }
            return max(0, px(bounds.minX) - px(r.minX), px(bounds.minY) - px(r.minY),
                       px(r.maxX) - px(bounds.maxX), px(r.maxY) - px(bounds.maxY))
        }
        let caretExcess = excessPixels(caret, clip), lastExcess = excessPixels(tail, clip)
        let selection = v.selectedRange
        let atEnd = selection.length == 0 && selection.location == v.text.utf16.count
        let samples = draft.samples
        let visible = frame.intersection(outer).intersection(w.safeAreaLayoutGuide.layoutFrame)
        let keyboard = w.convert(draft.keyboard, from: w.screen.coordinateSpace).intersection(w.bounds)
        let bottom = min(visible.maxY, a.minY, b.minY, keyboard.isEmpty ? w.bounds.maxY : keyboard.minY)
        let viewport = CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: max(0, bottom - visible.minY))
        let onScreen = excessPixels(v.convert(caret, to: w), viewport) == 0 &&
            excessPixels(v.convert(tail, to: w), viewport) == 0
        let screenshot = UIGraphicsImageRenderer(bounds: w.bounds).pngData { _ in
            w.drawHierarchy(in: w.bounds, afterScreenUpdates: false)
        }
        let prefix = draft.useParent ? "parent" : draft.extended ? "hit" : "long"
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cc_out/\(prefix)_\(name).png")
        do {
            try screenshot.write(to: url, options: .atomic)
            log.check(!screenshot.isEmpty, "\(name).shot", "window PNG", "bytes=\(screenshot.count)")
        } catch { log.check(false, "\(name).shot", "window PNG", "write failed") }

        // Count actual visual lines through UITextInput. Reading .layoutManager
        // on a TextKit 2 editor would switch it into compatibility mode.
        var ys = Set<Int>()
        for i in 0...v.text.utf16.count {
            if let p = v.position(from: v.beginningOfDocument, offset: i) {
                ys.insert(Int(v.caretRect(for: p).minY.rounded()))
            }
        }
        let raw = v.sizeThatFits(CGSize(width: frame.width, height: .greatestFiniteMagnitude)).height
        let wrapped = ["wrap", "word", "paste"].contains(name)
        let overflow = name == "word" || name == "paste"
        let one = name == "single" || name == "delete"
        let linesOK = one ? ys.count == 1 : ys.count >= (wrapped ? 8 : 2)
        log.check(absent && identity && linesOK && content.width <= frame.width + 1 && abs(offset.x) < 1,
                  "\(name).wrap", "edit, wrapped rows, no horizontal overflow",
                  "dictationAbsent=\(absent) edit=\(identity) lines=\(ys.count) content=\(points(content.width))x\(points(content.height))")
        if name == "single" { first = frame.height }
        let growth = one ? abs(frame.height - first) < 1 : overflow ? abs(frame.height - editorLimit) < 1 : frame.height > previous + 1
        previous = frame.height
        let h = min(ceil(raw), editorLimit)
        let fits = samples.contains { sample in
            guard let width = sample.width, let answer = sample.answer else { return false }
            return abs(width - frame.width) < 1 && abs(answer - h) < 1
        }
        let records = Set(samples.map { $0.detail }).sorted().joined(separator: "|")
        let wrapper = draft.extended ? h : max(44, h)
        let dimensions = "box=\(box(outer)) editor=\(box(frame)) fit=\(points(raw)) requests=\(records)"
        if draft.useParent {
            // A large touch area can be deliberate. Check actual downstream
            // geometry and visibility separately from the ideal-height oracle.
            let placed = samples.contains {
                abs(($0.width ?? -1) - frame.width) < 1 && abs(($0.answer ?? -1) - frame.height) < 1
            }
            let effective = frame.height - inset.top - inset.bottom
            log.check(placed && effective > 0 && abs(outer.height - frame.height - 48) < 1,
                      "\(name).size", "placed answer plus row",
                      "\(dimensions) effective=\(points(effective)) delta=\(points(frame.height - h))")
        } else {
            log.check(growth && fits && abs(frame.height - h) < 1 && abs(outer.height - wrapper - 48) < 1,
                      "\(name).size", "text fit to cap plus row", dimensions)
        }
        log.check(v.isFirstResponder && atEnd && caret.height > 0 && tail.height > 0 &&
                  caretExcess <= scale && lastExcess <= scale && onScreen,
                  "\(name).end", "caret and final glyph visible", "end=\(atEnd) caret=\(box(caret)) last=\(box(tail)) clip=\(box(v.bounds)) viewport=\(box(viewport)) physical=\(onScreen) excessPx=\(caretExcess),\(lastExcess) scale=\(scale)")
        let canScroll = v.isScrollEnabled && content.height > frame.height - inset.top - inset.bottom + 1 && offset.y > 1
        log.check(overflow ? canScroll : abs(offset.y) < 1,
                  "\(name).scroll", "internal scrolling on overflow only",
                  "enabled=\(v.isScrollEnabled) insetB=\(points(inset.bottom)) offset=\(points(offset.x)),\(points(offset.y))")
        if draft.extended {
            let gap = keyboard.minY - max(a.maxY, b.maxY)
            log.check(!keyboard.isEmpty && keyboard.height > 100 && gap >= -0.5,
                      "\(name).keyboard", "row above system keyboard", "frame=\(box(keyboard)) gap=\(points(gap))")
            let nilHeight = samples.contains { $0.height == nil && abs(($0.answer ?? -1) - h) < 1 }
            let large = samples.contains { $0.height == 600 && $0.answer == 600 }
            let upstream = draft.measurements.take()
            log.check(nilHeight && large && !upstream.isEmpty, "\(name).sweep", "ideal and 600 pt requests delivered",
                      "ideal=\(nilHeight) positive=\(large) layout=\(upstream)")
        }
        let lhs = hit(left, w, outer, 0), rhs = hit(right, w, outer, 1)
        log.check(lhs && rhs && abs(a.minY - b.minY) < 1 && a.minY >= frame.maxY && !a.intersects(b),
                  "\(name).row", "both buttons visible, hit and act",
                  "left=\(box(a)) right=\(box(b)) action=\(lhs),\(rhs)")
    }
}

@MainActor @_cdecl("cc_selftest_composerlong")
public func ccSelftestComposerLong() {
    LongRun(extended: false).start()
}

@MainActor @_cdecl("cc_selftest_composerhit")
public func ccSelftestComposerHit() {
    LongRun(extended: true).start()
}

@MainActor @_cdecl("cc_selftest_composerparent")
public func ccSelftestComposerParent() {
    LongRun(extended: true, useParent: true).start()
}
#endif
