import Foundation
import AuthenticationServices

// AuthenticationServices.swiftinterface 201-207, 224-243. No PRF extension
// exists here. Never claim support or manufacture a registration result.
public struct CCPRFAssertionInput {
    public struct InputValues {
        public init(saltInput1: Data, saltInput2: Data?) {}
    }
}
public struct CCPRFRegistrationInput {
    public static var checkForSupport: Self { Self() }
    public static func inputValues(_ values: CCPRFAssertionInput.InputValues) -> Self { Self() }
}
public struct CCPRFRegistrationOutput {
    public var isSupported: Bool { false }
}
extension ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest {
    public var g16_prf: CCPRFRegistrationInput? {
        get { nil }
        set {}
    }
}
extension ASAuthorizationPlatformPublicKeyCredentialRegistration {
    public var g16_prf: CCPRFRegistrationOutput? { nil }
}
