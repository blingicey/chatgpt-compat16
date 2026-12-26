#if targetEnvironment(simulator)
import Foundation
import PhotosUI
import AppIntents
import WidgetKit

@MainActor @_cdecl("cc_selftest_claudesystem")
public func ccSelftestClaudeSystem() {
    let log = CCRoundLog("claudesystem")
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
        log.done()
    }
}
#endif
