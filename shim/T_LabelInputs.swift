#if targetEnvironment(simulator)
import SwiftUI

// Inspect only the synthetic SwiftUI inputs, never a running app's AX tree.
// A missing marker is meaningful only after its native positive control worked.
@MainActor @_cdecl("cc_selftest_labelinputs")
public func cc_selftest_labelinputs() {
    let log = CCRoundLog("labelinputs")
    let original = "CCPlain", label = "CCOnLabel", value = "CCOnValue"
    let hint = "CCOnHint", identifier = "CCItemIdentifier"
    let oldLabel = "CCBaseLabel", oldValue = "CCBaseValue", built = "CCBuiltLabel"
    let tokens = [original, label, value, hint, identifier, oldLabel, oldValue, built]
    func markers<T>(_ sample: T) -> Set<String> {
        var output = ""
        dump(sample, to: &output, maxDepth: 32, maxItems: 3000)
        return Set(tokens.filter { output.contains($0) })
    }
    let button = Button(action: {}) { Text(verbatim: original) }
    let empty = button.accessibilityAddTraits([])
    let base = button.accessibilityLabel(Text(verbatim: oldLabel))
        .accessibilityValue(Text(verbatim: oldValue))
    let replaced = button.accessibilityLabel(Text(verbatim: oldLabel))
        .accessibilityValue(Text(verbatim: oldValue))
        .accessibilityLabel(Text(verbatim: label)).accessibilityValue(Text(verbatim: value))
    var readable = true
    @MainActor func control<T>(_ name: String, _ sample: T, _ expected: Set<String>) {
        let got = markers(sample)
        readable = readable && got == expected
        log.check(got == expected, name, "\(expected.sorted())", "\(got.sorted())")
    }
    control("plain", button, [original])
    control("empty", empty, [original])
    control("nativeLabel", button.accessibilityLabel(Text(verbatim: label)), [original, label])
    control("nativeValue", button.accessibilityValue(Text(verbatim: value)), [original, value])
    control("nativeHint", button.accessibilityHint(Text(verbatim: hint)), [original, hint])
    control("nativeID", button.accessibilityIdentifier(identifier), [original, identifier])
    control("nativeBase", base, [original, oldLabel, oldValue])
    control("nativeBuilt", button.accessibilityLabel(Text(verbatim: built)), [original, built])
    let next = markers(replaced)
    let canReplace = next.isSuperset(of: [original, label, value])
    log.check(canReplace, "nativeReplace", "new label and value", "\(next.sorted())")
    guard readable && canReplace else { log.done(); return }

    for enabled in [false, true] {
        let suffix = enabled ? "On" : "Off"
        @MainActor func check<T>(_ name: String, _ sample: T, _ marker: String) {
            control(name + suffix, sample, enabled ? [original, marker] : [original])
        }
        check("textLabel", button.accessibilityLabel(Text(verbatim: label), isEnabled: enabled), label)
        check("stringLabel", button.accessibilityLabel(label, isEnabled: enabled), label)
        check("textValue", button.accessibilityValue(Text(verbatim: value), isEnabled: enabled), value)
        check("stringValue", button.accessibilityValue(value, isEnabled: enabled), value)
        check("hint", button.accessibilityHint(hint, isEnabled: enabled), hint)
        check("identifier", button.accessibilityIdentifier(identifier, isEnabled: enabled), identifier)
        let expected = enabled ? next : markers(base)
        control("modifiedText" + suffix, base.accessibilityLabel(label, isEnabled: enabled)
            .accessibilityValue(Text(verbatim: value), isEnabled: enabled), expected)
        control("modifiedString" + suffix, base.accessibilityLabel(label, isEnabled: enabled)
            .accessibilityValue(value, isEnabled: enabled), expected)
    }
    let custom = button.accessibilityLabel { (_: CCPlaceholderContentView<Button<Text>>) in
        Text(verbatim: built)
    }
    control("builder", custom, [original, built])
    log.done()
}
#endif
