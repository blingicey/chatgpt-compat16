#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCSizeInputs: ObservableObject {
    @Published var shown = false
    @Published var native = true
    @Published var height: CGFloat = 180
}

private struct CCSizeContents: View {
    @ObservedObject var inputs: CCSizeInputs
    var body: some View {
        let panel = VStack(spacing: 0) {
            Color.blue.frame(height: inputs.height).background(CCWindowMark(61))
        }.frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.vertical, 14)
        if inputs.native {
            panel.presentationDetents([.height(inputs.height + 28)])
        } else {
            panel.presentationSizing(CCFittedPresentationSizing())
        }
    }
}
private struct CCSizeRoute: View {
    @ObservedObject var inputs: CCSizeInputs
    var body: some View {
        Color.gray.sheet(isPresented: $inputs.shown) {
            CCSizeContents(inputs: inputs).presentationDragIndicator(.visible)
        }
    }
}

// Compare the same window before/after presenting a system height detent
// and the fitted annotation panel. A fixed child alone cannot detect a
// sheet that incorrectly occupies the entire screen.
@MainActor @_cdecl("cc_selftest_layoutsheet")
public func cc_selftest_layoutsheet() {
    let log = CCRoundLog("layoutsheet", afterHost: true, timeout: 9), state = CCSizeInputs()
    _ = log.host(CCSizeRoute(inputs: state), staged: true) { w in
        var baseline = [Int:(CGRect,CGRect)]()
        var original: CCWindowBox?
        @MainActor func step(_ index: Int) {
            guard !w.isHidden else { return }
            let growing = index % 2 == 1
            if !growing {
                state.native = index < 2
                state.height = 180
                state.shown = true
            } else { state.height = 240 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                guard let sheet = w.rootViewController?.presentedViewController?.view,
                      let box = CCWindowBox.all(sheet)[61], box.window === w else {
                    log.check(false, "mount\(index)", "presented panel", "missing")
                    log.done()
                    return
                }
                let frame = sheet.convert(sheet.bounds, to: w), inner = box.rect
                log.check(abs(inner.height - state.height) < 0.51 && !frame.isEmpty,
                          "panel\(index)", "\(state.height)", "\(frame) \(inner)")
                if !growing { original = box }
                else { log.check(original === box, "identity\(index)", "same child", "\(original === box)") }
                if state.native { baseline[index] = (frame, inner) }
                else {
                    ccCompareWindow(log, "sheet\(index)", frame, baseline[index-2]?.0)
                    ccCompareWindow(log, "content\(index)", inner, baseline[index-2]?.1)
                }
                if index == 3 {
                    if let a = baseline[0]?.0, let b = baseline[1]?.0 {
                        log.check(abs(b.height-a.height-60) < 0.51, "control", "delta 60", "\(b.height-a.height)")
                    }
                    log.done()
                } else if index == 1 {
                    state.shown = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { step(2) }
                } else { step(index+1) }
            }
        }
        log.afterInitialLayout(in: w) { step(0) }
    }
}
#endif
