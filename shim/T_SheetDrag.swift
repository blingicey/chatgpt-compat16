#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Standalone XCTest target. There is no dismissal button and no programmatic
// write of false in this fixture. Verify the UI transition and the binding.
private final class CCDragRoute16: ObservableObject {
    @Published var shown = false
    var dismissed = 0
}

private struct CCDragHome16: View {
    @ObservedObject var route: CCDragRoute16
    var body: some View {
        Color.teal
            .sheet(isPresented: $route.shown, onDismiss: { route.dismissed += 1 }) {
                VStack(spacing: 0) {
                    Text("Info").frame(maxWidth: .infinity).frame(height: 64)
                        .accessibilityIdentifier("cc_library_drag")
                    ScrollView { Color.blue.frame(height: 1300) }
                }
                .presentationDetents([.medium, .large])
                .g16_presentationContentInteraction(.scrolls)
                .g16_presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .g16_presentationCornerRadius(17)
            }
    }
}

@MainActor @_cdecl("cc_selftest_sheetdrag")
public func cc_selftest_sheetdrag() {
    let log = CCRoundLog("sheetdrag", afterHost: true, timeout: 160)
    let route = CCDragRoute16()
    _ = log.host(CCDragHome16(route: route), staged: true) { window in
        window.windowLevel = UIWindow.Level(rawValue: 1)
        window.makeKeyAndVisible()
        log.afterInitialLayout(in: window) {
            route.shown = true
            @MainActor func waitForDismissal() {
                guard !window.isHidden else { return }
                if route.dismissed > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        let closed = window.rootViewController?.presentedViewController == nil
                        log.check(closed && !route.shown && route.dismissed == 1, "sheet.dismiss",
                                  "one dismissal with binding reset",
                                  "closed=\(closed) shown=\(route.shown) callbacks=\(route.dismissed)")
                        log.done()
                    }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { waitForDismissal() }
                }
            }
            @MainActor func ready(_ left: Int) {
                guard !window.isHidden else { return }
                if let vc = window.rootViewController?.presentedViewController,
                   !vc.isBeingPresented, let s = vc.sheetPresentationController,
                   vc.view.window === window, s.detents.first?.identifier == .medium,
                   s.selectedDetentIdentifier == nil || s.selectedDetentIdentifier == .medium,
                   (0.3...0.7).contains(vc.view.bounds.height / window.bounds.height) {
                    log.check(!vc.isModalInPresentation && route.shown && route.dismissed == 0,
                              "sheet.ready", "medium, interactive",
                              "locked=\(vc.isModalInPresentation) height=\(vc.view.bounds.height)")
                    waitForDismissal()
                } else if left > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { ready(left - 1) }
                } else {
                    log.check(false, "sheet.ready", "medium, interactive", "not presented")
                    log.done()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { ready(100) }
        }
    }
}
#endif
