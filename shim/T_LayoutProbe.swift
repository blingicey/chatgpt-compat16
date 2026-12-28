#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Standalone timing control. The viewport belongs to the outer ScrollView,
// not to a row or its intrinsic content. Record both first and settled size.
private struct CCTrialWidth: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
private struct CCTrialPages: View {
    @State private var width: CGFloat?
    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { index in
                    Color.red.frame(height: 24).background(CCWindowMark(index)).frame(width: width)
                }
            }
        }.background(GeometryReader { g in
            Color.clear.preference(key: CCTrialWidth.self, value: g.size.width)
        }).onPreferenceChange(CCTrialWidth.self) { width = $0 }.frame(width: 254, height: 48)
    }
}
@MainActor @_cdecl("cc_selftest_layoutprobe")
public func cc_selftest_layoutprobe() {
    let log = CCRoundLog("layoutprobe", afterHost: true)
    _ = log.host(CCTrialPages(), staged: true) { window in
        log.afterInitialLayout(in: window) {
            let marks = CCWindowBox.all(window)
            log.trace("mounted keys=\(marks.keys.sorted())")
            let mark = marks[0]
            log.check(mark?.rect.width == 254, "bounds", "254",
                      "first=\(mark?.first?.width ?? -1) settled=\(mark?.rect.width ?? -1)")
            log.done()
        }
    }
}
#endif
