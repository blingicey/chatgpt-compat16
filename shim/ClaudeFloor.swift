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
