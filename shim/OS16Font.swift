import SwiftUI

@_silgen_name("cc16_font_design")
private func cc16FontDesign<V: View>(_ view: V, _ design: Font.Design?) -> AnyView

// The concrete Text overload must stay a Text so it can be concatenated.
@_silgen_name("cc16_text_font_design")
private func cc16TextFontDesign(_ text: Text, _ design: Font.Design?) -> Text

extension Text {
    public nonisolated func g16_fontDesign(_ design: Font.Design?) -> Text {
        cc16TextFontDesign(self, design)
    }
}

extension View {
    public nonisolated func g16_fontDesign(_ design: Font.Design?) -> some View {
        cc16FontDesign(self, design)
    }
}

#if targetEnvironment(simulator)
@_silgen_name("cc_check_symbol")
private func ccCheckSymbol() -> Int32
@_silgen_name("cc_coarse_values_check")
private func ccCoarseValuesCheck() -> Int32
@_silgen_name("cc_coarse_postback_check")
private func ccCoarsePostbackCheck() -> Int32

@MainActor @_cdecl("cc_selftest_early16")
public func cc_selftest_early16() {
    let log = CCRoundLog("early16")
    let found = ccCheckSymbol()
    log.check(found == 1, "symbol", "fixture function at offset zero", "\(found)")
    // Keep testing the generic 328/342 entry as well as the Claude overload.
    func asView<V: View>(_ value: V, _ design: Font.Design?) -> some View {
        value.g16_fontDesign(design)
    }
    let stack = VStack {
        asView(Text("Rounded"), .rounded)
        asView(Text("Inherited"), nil)
    }
    let host = UIHostingController(rootView: stack)
    let size = host.sizeThatFits(in: CGSize(width: 300, height: 200))
    log.check(size.width > 0 && size.height > 0, "fontDesign", "two measured labels", "\(size)")
    let sample = Text(verbatim: "iiiiiiii")
    let mono: Text = sample.g16_fontDesign(.monospaced)
    let reset: Text = sample.g16_fontDesign(nil)
    let plainWidth = ImageRenderer(content: sample).cgImage?.width ?? 0
    let monoWidth = ImageRenderer(content: mono).cgImage?.width ?? 0
    let resetWidth = ImageRenderer(content: reset).cgImage?.width ?? 0
    let valid: Bool
    if #available(iOS 16.1, *) {
        valid = mono != sample && monoWidth > plainWidth
    } else {
        valid = mono == sample && reset == sample && monoWidth == plainWidth
    }
    log.check(valid && plainWidth > 0 && resetWidth == plainWidth, "text.fontDesign",
              "native monospaced or original Text on 16.0, reset to plain",
              "widths=\(plainWidth)/\(monoWidth)/\(resetWidth)")
    let matches = ccCoarseValuesCheck()
    let expected: Int32
    if #available(iOS 16.1, *) { expected = 3 } else { expected = 0 }
    log.check(matches == expected, "coarse", "local values valid, \(expected) native matches", "\(matches)")
    let postback = ccCoarsePostbackCheck()
    log.check(postback == (expected == 0 ? 0 : 1), "postback",
              "16.0 unsupported completion once, 16.1+ native", "native=\(postback)")
    log.done()
}
#endif
