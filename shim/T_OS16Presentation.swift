#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import PencilKit

@MainActor @_cdecl("cc_selftest_os16ui")
public func cc_selftest_os16ui() {
    let log = CCRoundLog("os16ui")
    let bitmap = PKEraserTool.EraserType.bitmap
    let eraser = PKEraserTool(bitmap, g16_width: 12)
    log.check(eraser.eraserType == bitmap && bitmap.g16_validWidthRange.contains(12),
              "eraser", "bitmap eraser with a usable range", "\(eraser.eraserType)")
    let detail = CCPresentationBackgroundInteraction.enabled(upThrough: .medium)
    log.check(detail.detent == .medium, "detent", "preserve bound", "\(String(describing: detail.detent))")
    let scroll = UIScrollView()
    scroll.alwaysBounceHorizontal = true
    scroll.alwaysBounceVertical = false
    let box = CCLegacyBounce.Box()
    box.apply(scroll, always: true, axes: .vertical)
    log.check(scroll.alwaysBounceVertical && scroll.alwaysBounceHorizontal,
              "bounce", "vertical changed, horizontal retained", "\(scroll.alwaysBounceVertical)")
    box.apply(scroll, always: false, axes: .horizontal)
    log.check(!scroll.alwaysBounceVertical && !scroll.alwaysBounceHorizontal,
              "axes", "restore old axis, take over new one", "\(scroll.alwaysBounceHorizontal)")
    box.restore(scroll)
    log.check(!scroll.alwaysBounceVertical && scroll.alwaysBounceHorizontal,
              "detach", "restore both", "\(scroll.alwaysBounceHorizontal)")

    // Instantiate, mount and tear down the opaque results in one graph.
    let root = ScrollView { Text("sheet").buttonBorderShape(.g16_circle) }
        .g16_scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .g16_menuActionDismissBehavior(.disabled)
        .g16_presentationBackground(Color.red)
        .g16_presentationCornerRadius(18)
        .g16_presentationBackgroundInteraction(detail)
        .g16_presentationContentInteraction(.resizes)
        .g16_presentationCompactAdaptation(.popover)
        .g16_presentationCompactAdaptation(horizontal: .none, vertical: .fullScreenCover)
    let host = UIHostingController(rootView: root)
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
    window.rootViewController = host
    window.isHidden = false
    host.g16_safeAreaRegions = []
    host.view.layoutIfNeeded()
    log.check(host.g16_safeAreaRegions.isEmpty, "disable", "all insets disabled", "\(host.g16_safeAreaRegions.rawValue)")
    host.g16_safeAreaRegions = .all
    host.view.layoutIfNeeded()
    log.check(host.g16_safeAreaRegions == .all, "enable", "insets enabled", "\(host.g16_safeAreaRegions.rawValue)")
    log.check(!host.view.bounds.isEmpty, "mount", "nonempty hosted view", "\(host.view.bounds)")
    window.isHidden = true
    window.rootViewController = nil
    log.done()
}
#endif
