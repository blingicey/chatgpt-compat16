// 16.4-only imports referenced by Claude even on earlier versions.
import AppIntents
import AuthenticationServices
import Foundation
import SwiftUI

extension CCForegroundContinuableIntent {
    // The only AppIntentError furnished by 16.2. Never execute the
    // continuation without a foreground handoff from the system.
    public func needsToContinueInForegroundError(
        _ dialog: IntentDialog?, continuation: (@MainActor () async throws -> Void)?
    ) -> AppIntentError { .restartPerform }
}

extension URLResourceValues {
    // Do not substitute fileResourceIdentifier, an opaque value that is
    // not necessarily numeric. Unsupported keys return nil on older iOS.
    public var g16_fileIdentifier: UInt64? {
        (allValues[URLResourceKey(rawValue: "NSURLFileIdentifierKey")] as? NSNumber)?.uint64Value
    }
}

@_silgen_name("cc_floor_monospace")
private func ccFloorMonospace(_ text: Text, _ active: Bool) -> Text

extension Text {
    public func g16_monospaced(_ active: Bool) -> Text {
        ccFloorMonospace(self, active)
    }
}

// Keep the environment values, browser preference and all async entry
// points in one image, even when the system has a subset of them.
@MainActor public struct CCWebAuthenticationSession {
    nonisolated init() {}
    public struct BrowserSession: Sendable {
        let isEphemeral: Bool
        public static var ephemeral: Self { Self(isEphemeral: true) }
        public static var shared: Self { Self(isEphemeral: false) }
    }
}

// Do not fabricate a detached window if the requesting scene is gone.
@MainActor func ccAuthAnchor() -> UIWindow? {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        .filter { $0.activationState == .foregroundActive }.compactMap { $0.keyWindow }
        .filter { !$0.isHidden && $0.windowLevel == .normal && $0.rootViewController != nil }
    return windows.count == 1 ? windows.first : nil
}

extension EnvironmentValues {
    public var g16_authorizationController: CCAuthorizationController { .init() }
    public var g16_webAuthenticationSession: CCWebAuthenticationSession { .init() }
}

#if targetEnvironment(simulator)
@_silgen_name("cc_floor_witness_test")
private func ccFloorWitnessTest(_ a: UUID, _ b: UUID) -> Int

@MainActor func ccFloorChecks(_ log: CCRoundLog) {
    let lower = UUID(uuid: (0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,0,255))
    let upper = UUID(uuid: (0,0,0,0, 0,0,0,0, 0,0,0,0, 0,0,1,0))
    let bits = ccFloorWitnessTest(lower, upper)
    log.check(bits & 1 == 1, "floor.uuid", "ordered across byte boundary", "bits=\(bits)")
    log.check(bits & 2 == 2, "floor.intent", "four Never associated types", "bits=\(bits)")
    let id = URLResourceValues().g16_fileIdentifier
    log.check(id == nil, "floor.file", "nil for missing file identifier", "present=\(id != nil)")
    let text = Text("42")
    let off = text.g16_monospaced(false)
    let on = text.g16_monospaced(true)
    let correct: Bool
    if #available(iOS 16.4, *) { correct = on != off }
    else { correct = off == text && on == text.font(.system(.body, design: .monospaced)) }
    log.check(correct, "floor.text", "distinct enabled and disabled styles",
              "changed=\(on != off) disabledMatchesBase=\(off == text)")
}
#endif
