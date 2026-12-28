#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Standalone XCTest target. There is no dismissal button and no programmatic
// write of false in this fixture. Verify the UI transition and the binding.
private final class CCDragRoute16: ObservableObject {
    @Published var shown = false
    @Published var stop = PresentationDetent.medium
    var dismissed = 0
    weak var marker: UILabel?
}

private struct CCDragTitle16: UIViewRepresentable {
    let route: CCDragRoute16
    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.text = "Info"
        label.textAlignment = .center
        label.isAccessibilityElement = true
        label.accessibilityTraits = .staticText
        label.accessibilityIdentifier = "cc_library_drag"
        label.isUserInteractionEnabled = true
        return label
    }
    func updateUIView(_ label: UILabel, context: Context) { route.marker = label }
}

private struct CCDragHome16: View {
    @ObservedObject var route: CCDragRoute16
    var body: some View {
        Color.teal
            .sheet(isPresented: $route.shown, onDismiss: { route.dismissed += 1 }) {
                VStack(spacing: 0) {
                    CCDragTitle16(route: route).frame(maxWidth: .infinity).frame(height: 64)
                    ScrollView { Color.blue.frame(height: 1300) }
                }
                .presentationDetents([.medium, .large], selection: $route.stop)
                .g16_presentationContentInteraction(.scrolls)
                .g16_presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .g16_presentationCornerRadius(17)
            }
    }
}

@MainActor @_cdecl("cc_selftest_sheetdrag")
public func cc_selftest_sheetdrag() {
    let log = CCRoundLog("sheetdrag", afterHost: true, timeout: 330)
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
                let modal = window.rootViewController?.presentedViewController
                let sheet = modal?.sheetPresentationController
                let frame = route.marker.map { $0.convert($0.bounds, to: window) } ?? .zero
                let medium = sheet?.detents.contains(where: { $0.identifier == .medium }) == true
                let selected = sheet?.selectedDetentIdentifier
                let kind = selected == nil ? "nil" : selected == .medium ? "medium" : selected == .large ? "large" : "other"
                let info = "requested=\(route.shown) modal=\(modal != nil) presenting=\(modal?.isBeingPresented == true) sameWindow=\(modal?.viewIfLoaded?.window === window) markerWindow=\(route.marker?.window === window) medium=\(medium) selected=\(kind) modelMedium=\(route.stop == .medium) y=\(frame.midY) height=\(modal?.viewIfLoaded?.bounds.height ?? 0)"
                if left == 100 || left == 75 { log.trace(info) }
                // A medium sheet can use a full-height backing view. Measure
                // the actual drag handle in its window, not the backing bounds.
                if let vc = modal, !vc.isBeingPresented, vc.viewIfLoaded?.window === window,
                   medium, route.stop == .medium, selected != .large,
                   route.marker?.window === window, !frame.isEmpty,
                   (0.38...0.63).contains(frame.midY / window.bounds.height) {
                    log.check(!vc.isModalInPresentation && route.shown && route.dismissed == 0,
                              "sheet.ready", "medium, interactive",
                              "locked=\(vc.isModalInPresentation) \(info)")
                    waitForDismissal()
                } else if left > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { ready(left - 1) }
                } else {
                    log.check(false, "sheet.ready", "medium, interactive", info)
                    log.done()
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { ready(100) }
        }
    }
}
#endif
