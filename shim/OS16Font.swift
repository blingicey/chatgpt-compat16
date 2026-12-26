import SwiftUI

@_silgen_name("cc16_font_design")
private func cc16FontDesign<V: View>(_ view: V, _ design: Font.Design?) -> AnyView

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
    let stack = VStack {
        Text("Rounded").g16_fontDesign(.rounded)
        Text("Inherited").g16_fontDesign(nil)
    }
    let host = UIHostingController(rootView: stack)
    let size = host.sizeThatFits(in: CGSize(width: 300, height: 200))
    log.check(size.width > 0 && size.height > 0, "fontDesign", "two measured labels", "\(size)")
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
