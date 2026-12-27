#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private struct CCSpokenCases: View {
    private func item(_ text: String) -> Button<Text> {
        Button(action: {}) { Text(verbatim: text) }
    }
    private var existing: ModifiedContent<Button<Text>, AccessibilityAttachmentModifier> {
        item("CCItem").accessibilityLabel(Text(verbatim: "CCBaseLabel"))
            .accessibilityValue(Text(verbatim: "CCBaseValue"))
    }
    var body: some View {
        VStack(spacing: 10) {
            item("CCPlain").accessibilityIdentifier("cc.plain")
            item("CCOriginal")
                .accessibilityLabel(Text(verbatim: "CCOffLabel"), isEnabled: false)
                .accessibilityIdentifier("cc.labelOff")
            item("CCOriginal")
                .accessibilityLabel(String("CCOnLabel"), isEnabled: true)
                .accessibilityIdentifier("cc.labelOn")
            item("CCValue")
                .accessibilityValue(String("CCOffValue"), isEnabled: false)
                .accessibilityIdentifier("cc.valueOff")
            item("CCValue")
                .accessibilityValue(Text(verbatim: "CCOnValue"), isEnabled: true)
                .accessibilityIdentifier("cc.valueOn")
            item("CCHint")
                .accessibilityHint(String("CCOffHint"), isEnabled: false)
                .accessibilityIdentifier("cc.hintOff")
            item("CCHint")
                .accessibilityHint(String("CCOnHint"), isEnabled: true)
                .accessibilityIdentifier("cc.hintOn")
            existing.accessibilityLabel(String("CCDroppedLabel"), isEnabled: false)
                .accessibilityValue(Text(verbatim: "CCDroppedValue"), isEnabled: false)
                .accessibilityIdentifier("cc.keep")
            existing.accessibilityLabel(String("CCNextLabel"), isEnabled: true)
                .accessibilityValue(String("CCNextValue"), isEnabled: true)
                .accessibilityIdentifier("cc.replace")
            existing
                .g16_accessibilityAction(.init(named: Text(verbatim: "CCUnavailable")), intent: CCOpenURLIntent())
                .accessibilityIdentifier("cc.intent")
            item("CCBuilder")
                .accessibilityLabel { (_: CCPlaceholderContentView<Button<Text>>) in
                    Text(verbatim: "CCBuiltLabel")
                }
                .accessibilityIdentifier("cc.builder")
        }
    }
}

@MainActor @_cdecl("cc_selftest_spokenlabels")
public func cc_selftest_spokenlabels() {
    let log = CCRoundLog("spokenlabels", afterHost: true)
    let sample = CCSpokenCases()
    _ = log.host(sample, staged: true) { w in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            log.afterInitialLayout(in: w) {
                var found: [String: NSObject] = [:]
                var seen = Set<ObjectIdentifier>()
                @MainActor func walk(_ object: NSObject, depth: Int) {
                    guard depth < 24, seen.count < 200,
                          seen.insert(ObjectIdentifier(object)).inserted else { return }
                    if let view = object as? UIView, view.window !== w { return }
                    if let id = (object as? UIAccessibilityIdentification)?.accessibilityIdentifier,
                       id.hasPrefix("cc.") { found[id] = object }
                    let children = object.accessibilityElements ?? []
                    for case let child as NSObject in children.prefix(32) {
                        walk(child, depth: depth + 1)
                    }
                    let count = object.accessibilityElementCount()
                    if count > 0 && count <= 32 {
                        for i in 0..<count {
                            if let child = object.accessibilityElement(at: i) as? NSObject {
                                walk(child, depth: depth + 1)
                            }
                        }
                    }
                    if let view = object as? UIView {
                        for child in view.subviews { walk(child, depth: depth + 1) }
                    }
                }
                if let root = w.rootViewController?.view { walk(root, depth: 0) }
                log.trace("visited=\(seen.count) controls=\(found.count)")
                if found.isEmpty {
                    // Diagnostics only. A mirror cannot establish what UIKit
                    // actually exposes to accessibility clients.
                    var text = ""
                    dump(sample.body, to: &text, maxDepth: 32, maxItems: 3000)
                    for token in ["CCPlain", "CCOnLabel", "CCOnValue", "CCOnHint", "CCBaseLabel",
                                  "CCDroppedLabel", "CCNextLabel", "CCBuiltLabel"] {
                        log.trace("mirror \(token)=\(text.contains(token))")
                    }
                }
                @MainActor func matches(_ id: String, label: String, value: String? = nil, hint: String? = nil) {
                    guard let node = found["cc." + id] else {
                        log.check(false, id, "fixture element", "missing")
                        return
                    }
                    let rightLabel = node.accessibilityLabel == label
                    let rightValue = (node.accessibilityValue ?? "") == (value ?? "")
                    let rightHint = (node.accessibilityHint ?? "") == (hint ?? "")
                    log.check(rightLabel && rightValue && rightHint, id, "matching label, value and hint",
                              "label=\(rightLabel) value=\(rightValue) hint=\(rightHint)")
                }
                matches("plain", label: "CCPlain")
                matches("labelOff", label: "CCOriginal")
                matches("labelOn", label: "CCOnLabel")
                matches("valueOff", label: "CCValue")
                matches("valueOn", label: "CCValue", value: "CCOnValue")
                matches("hintOff", label: "CCHint")
                matches("hintOn", label: "CCHint", hint: "CCOnHint")
                matches("keep", label: "CCBaseLabel", value: "CCBaseValue")
                matches("replace", label: "CCNextLabel", value: "CCNextValue")
                matches("builder", label: "CCBuiltLabel")
                matches("intent", label: "CCBaseLabel", value: "CCBaseValue")
                if let node = found["cc.intent"] {
                    let absent = !(node.accessibilityCustomActions ?? []).contains { $0.name == "CCUnavailable" }
                    log.check(absent && node.accessibilityTraits.contains(.button), "intent.control",
                              "no unavailable action, native button preserved", "absent=\(absent)")
                }
                log.done()
            }
        }
    }
}
#endif
