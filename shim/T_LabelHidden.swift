#if targetEnvironment(simulator)
import SwiftUI
import Foundation

// The native modifier can express "hidden", "explicitly visible", and
// "leave visibility alone". Verify the three controls are reproducible
// and distinguishable before inspecting the conditional overload.
@MainActor @_cdecl("cc_selftest_labelhidden")
public func cc_selftest_labelhidden() {
    let log = CCRoundLog("labelhidden")
    let button = Button(action: {}) { Text(verbatim: "CCVisibilityControl") }
    func representation<V: View>(_ view: V) -> String {
        var text = ""
        dump(view, to: &text, maxDepth: 32, maxItems: 1000)
        // Identity addresses are not properties of an accessibility label.
        return text.replacingOccurrences(of: "0x[0-9a-fA-F]+", with: "ptr", options: .regularExpression)
    }
    let hidden = representation(button.accessibilityHidden(true))
    let shown = representation(button.accessibilityHidden(false))
    let neutral = representation(button.accessibilityAddTraits([]))
    let stable = hidden == representation(button.accessibilityHidden(true)) &&
        shown == representation(button.accessibilityHidden(false)) &&
        neutral == representation(button.accessibilityAddTraits([]))
    let distinct = Set([hidden, shown, neutral]).count == 3 &&
        [hidden, shown, neutral].allSatisfy { $0.contains("CCVisibilityControl") }
    log.check(stable && distinct, "controls", "three stable native modifiers",
              "stable=\(stable) distinct=\(distinct)")
    guard stable && distinct else { log.done(); return }
    for flag in [false, true] {
        let active = representation(button.accessibilityHidden(flag, isEnabled: true))
        let disabled = representation(button.accessibilityHidden(flag, isEnabled: false))
        log.check(active == (flag ? hidden : shown), "enabled\(flag)", "native visibility",
                  "visible=\(active == shown) hidden=\(active == hidden)")
        log.check(disabled == neutral, "disabled\(flag)", "no visibility override",
                  "visible=\(disabled == shown) hidden=\(disabled == hidden)")
    }
    log.done()
}
#endif
