#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private struct CCLayoutViewFixture: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { UIView() }
    func updateUIView(_ view: UIView, context: Context) {}
}

private struct CCLayoutVCFixture: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }
    func updateUIViewController(_ view: UIViewController, context: Context) {}
}

// The C self-test entry deliberately calls these defaults even on 16.0.
// Check the value consumed by a caller compiled for a newer OS. The system
// protocol on iOS 16 does not itself need to request these witnesses.
@available(iOS 16.1, *)
@MainActor @_cdecl("cc_selftest_layout16")
public func cc_selftest_layout16() {
    let log = CCRoundLog("layout16")
    log.trace("UIViewRepresentable._layoutOptions")
    let view = CCLayoutViewFixture.g16__layoutOptions(UIView())
    log.check(view.rawValue == 0, "view", "empty", "\(view.rawValue)")
    log.trace("UIViewControllerRepresentable._layoutOptions")
    let controller = CCLayoutVCFixture.g16__layoutOptions(UIViewController())
    log.check(controller.rawValue == 0, "controller", "empty", "\(controller.rawValue)")
    log.done()
}
#endif
