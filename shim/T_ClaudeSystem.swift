#if targetEnvironment(simulator)
import Foundation
import PhotosUI
import AppIntents
import WidgetKit
import PencilKit

@_silgen_name("cc_picker_test")
private func ccPickerTest(_ item: CCPickerInkingItem) -> Int32
import SwiftUI

@MainActor @_cdecl("cc_selftest_claudesystem")
public func ccSelftestClaudeSystem() {
    let log = CCRoundLog("claudesystem")
    // The device SDK cache is incomplete. Check the actual simulator runtime
    // for the hard dependency of the maps bridge without loading the app.
    let gl = dlopen("/System/Library/Frameworks/GLKit.framework/GLKit", RTLD_LAZY | RTLD_LOCAL)
    log.check(gl != nil, "gmaps.glkit", "loadable", gl == nil ? "missing" : "loaded")
    if let gl { dlclose(gl) }
    var delivered = false
    let label = Text("Capture").g16_onCameraCaptureEvent(isEnabled: true) { _ in delivered = true }
    log.check(!delivered && label is Text, "camera.identity", "Text with no event", "\(type(of: label))")
    var config = PHPickerConfiguration()
    config.selectionLimit = 4
    config.filter = .images
    config.g16_mode = .compact
    log.check(config.g16_mode == .standard, "picker.style", "standard", "\(config.g16_mode)")
    log.check(config.selectionLimit == 4 && config.filter != nil, "picker.preserve", "4/images", "\(config.selectionLimit)")
    let parameter = IntentParameter<String>(description: "Message", default: nil,
        g16_inputOptions: nil, requestValueDialog: nil, inputConnectionBehavior: .default)
    log.check(type(of: parameter) == IntentParameter<String>.self, "intent.parameter", "String", "\(type(of: parameter))")
    let localURL = URL(fileURLWithPath: "/")
    let intent = CCOpenURLIntent(localURL)
    log.check(intent.url == localURL && CCOpenURLIntent().url == nil, "intent.init", "stored", "\(intent.url != nil)")
    Task { @MainActor in
        do {
            let controls = try await CCControlCenter.shared.ccCurrentControls()
            log.check(controls.isEmpty, "controls", "0", "\(controls.count)")
        } catch { log.check(false, "controls", "0", "error") }
        do {
            _ = try await intent.perform()
            log.check(false, "intent.unsupported", "unsupported", "succeeded")
        } catch {
            log.check((error as? CocoaError)?.code == .featureUnsupported,
                      "intent.unsupported", "unsupported", "\(error)")
        }
        let item = CCPickerInkingItem.ccAllocate(type: .pen, color: .blue, width: 8, identifier: "pen")
        let picked = ccPickerTest(item)
        log.check(item.identifier == "pen" && picked == 1, "picker.ink", "selected", "status=\(picked)")
        let icon = Image(systemName: "pencil").g16_widgetAccentedRenderingMode(.desaturated)
        log.check(icon is Image && EnvironmentValues.g16_ShowsWidgetBackgroundKey.defaultValue,
                  "widget.original", "image, normal background", "\(type(of: icon))")
        let closed = Text("Test").g16_manageSubscriptionsSheet(isPresented: .constant(false), subscriptionGroupID: "")
        let host = UIHostingController(rootView: closed)
        let size = host.sizeThatFits(in: CGSize(width: 240, height: 120))
        log.check(closed is AnyView && size.width > 0 && size.height > 0,
                  "subscription.closed", "measurable legacy modifier", "\(size)")
        await ccTestClaudeMedia(log)
        await ccTestClaudeServices(log)
        await ccTestClaudeAuthorization(log)
        await ccTestClaudeWeb(log)
        log.done()
    }
}
#endif
