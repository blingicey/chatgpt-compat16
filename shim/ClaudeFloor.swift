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

extension Text {
    public func g16_monospaced(_ active: Bool) -> Text {
        active ? font(.system(.body, design: .monospaced)) : self
    }
}

// Keep the three related nonfrozen types, key paths and async entry
// points in the same image. No request or user interaction is initiated.
// Even on newer systems do not mix stand-in metadata with system values.
@MainActor public struct CCWebAuthenticationSession {
    nonisolated init() {}
    public struct BrowserSession: Sendable {
        public static var ephemeral: Self { Self() }
    }
}

public enum CCASAuthorizationResult {
    case passkeyAssertion(ASAuthorizationPlatformPublicKeyCredentialAssertion)
    case passkeyRegistration(ASAuthorizationPlatformPublicKeyCredentialRegistration)
    case securityKeyAssertion(ASAuthorizationSecurityKeyPublicKeyCredentialAssertion)
}

@MainActor public struct CCAuthorizationController {
    nonisolated init() {}
    public func performRequests(_ requests: [ASAuthorizationRequest]) async throws -> CCASAuthorizationResult {
        throw CancellationError()
    }
    public func performRequest(_ request: ASAuthorizationRequest) async throws -> CCASAuthorizationResult {
        throw CancellationError()
    }
    public func performRequest(
        _ request: ASAuthorizationRequest, options: ASAuthorizationController.RequestOptions
    ) async throws -> CCASAuthorizationResult {
        throw CancellationError()
    }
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
    let unchanged = text.g16_monospaced(false) == text
    let changed = text.g16_monospaced(true) != text
    log.check(unchanged && changed, "floor.text", "font applied only when requested",
              "unchanged=\(unchanged) changed=\(changed)")
}
#endif
