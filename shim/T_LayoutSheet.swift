#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCSizeInputs: ObservableObject {
    @Published var shown = false
    @Published var variant = 0
    @Published var height: CGFloat = 180
}

private struct CCSizeContents: View {
    @ObservedObject var inputs: CCSizeInputs
    var body: some View {
        let panel = VStack(spacing: 0) {
            Color.blue.frame(height: inputs.height).background(CCWindowMark(61))
        }.frame(maxWidth: .infinity).padding(.horizontal, 16).padding(.vertical, 14)
        if inputs.variant < 0 {
            // Negative control: exact result of the original identity shim.
            panel
        } else if inputs.variant == 0 {
            panel.presentationDetents([.height(inputs.height + 28)])
        } else if inputs.variant == 2 {
            panel.presentationSizing(CCFormPresentationSizing().fitted(horizontal: false, vertical: true))
        } else if inputs.variant == 3 {
            // Takes any height, like the photo grid: must stay large.
            VStack(spacing: 0) { panel; Spacer(minLength: 0) }.presentationSizing(CCFittedPresentationSizing())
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
    ccCompareSheet("layoutsheet", modes: [0,1])
}
@MainActor @_cdecl("cc_selftest_layoutform")
public func cc_selftest_layoutform() {
    ccCompareSheet("layoutform", modes: [0,-1,2,3])
}

@MainActor private func ccCompareSheet(_ name: String, modes: [Int]) {
    let log = CCRoundLog(name, afterHost: true, timeout: 40), state = CCSizeInputs()
    _ = log.host(CCSizeRoute(inputs: state), staged: true) { w in
        var baseline = [Int:(CGRect,CGRect)]()
        var large = [Int:(CGRect,CGRect)]()
        var original: CCWindowBox?
        var shrunk = false
        @MainActor func step(_ index: Int) {
            guard !w.isHidden else { return }
            let growing = index % 2 == 1
            if !growing {
                state.variant = modes[index / 2]
                state.height = 180
                state.shown = true
            } else { state.height = 240 }
            @MainActor func measure(_ remaining: Int) {
                guard let sheet = w.rootViewController?.presentedViewController?.view,
                      let box = CCWindowBox.all(sheet)[61], box.window === w else {
                    if remaining > 0 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { measure(remaining-1) }
                        return
                    }
                    log.trace("presented=\(w.rootViewController?.presentedViewController != nil) scene=\(w.windowScene != nil)")
                    log.check(false, "mount\(index)", "presented panel", "missing")
                    log.done()
                    return
                }
                let frame = sheet.convert(sheet.bounds, to: w), inner = box.rect
                log.check(abs(inner.height - state.height) < 0.51 && !frame.isEmpty,
                          "panel\(index)", "\(state.height)", "\(frame) \(inner)")
                if !growing { original = box }
                else { log.check(original === box, "identity\(index)", "same child", "\(original === box)") }
                if state.variant == 0 { baseline[index % 2] = (frame, inner) }
                else if state.variant < 0 {
                    let ref = baseline[index%2]?.0 ?? .zero
                    log.trace("identity body sheet=\(frame) control=\(ref)")
                    log.check(!ref.isEmpty && frame.height > ref.height + 1, "negative\(index)",
                              "larger than \(ref.height)", "\(frame.height)")
                    large[index % 2] = (frame, inner)
                } else if state.variant > 1 {
                    // form.fitted belongs to the app's own sheet code, and flexible content has no height of its own.
                    ccCompareWindow(log, "large\(index)", frame, large[index%2]?.0)
                } else {
                    ccCompareWindow(log, "sheet\(index)", frame, baseline[index%2]?.0)
                    ccCompareWindow(log, "content\(index)", inner, baseline[index%2]?.1)
                }
                if growing, state.variant == 1, !shrunk {
                    shrunk = true
                    state.height = 180
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                        ccCompareWindow(log, "shrink", sheet.convert(sheet.bounds, to: w), baseline[0]?.0)
                        next(index, growing)
                    }
                } else { next(index, growing) }
            }
            @MainActor func next(_ index: Int, _ growing: Bool) {
                if index+1 == modes.count*2 {
                    if let a = baseline[0]?.0, let b = baseline[1]?.0 {
                        log.check(abs(b.height-a.height-60) < 0.51, "control", "delta 60", "\(b.height-a.height)")
                    }
                    log.done()
                } else if growing {
                    state.shown = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { step(index+1) }
                } else { step(index+1) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { measure(8) }
        }
        log.afterInitialLayout(in: w) { step(0) }
    }
}
#endif
