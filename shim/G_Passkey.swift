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
@_silgen_name("cc_authorization_registration")
private func ccClaudeRegistrationEnabled() -> Int32

// Keep a Boolean hint on the requesting object only. Never attach PRF
// input material to the actual system request on 16. The Claude delegate
// propagates the hint only for a matching, successful registration.
enum CCRegistrationPRF {
    private static var key: UInt8 = 0
    static func mark(_ object: AnyObject, _ requested: Bool) {
        let flag = requested ? NSNumber(value: true) : nil
        objc_setAssociatedObject(object, &key, flag, .OBJC_ASSOCIATION_RETAIN)
    }
    static func requested(_ object: AnyObject) -> Bool {
        objc_getAssociatedObject(object, &key) != nil
    }
    static func unsupported(_ object: AnyObject) -> CCPRFRegistrationOutput? {
        requested(object) ? CCPRFRegistrationOutput() : nil
    }
}
extension ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest {
    public var g16_prf: CCPRFRegistrationInput? {
        get { nil }
        set {
            if ccClaudeRegistrationEnabled() != 0 {
                CCRegistrationPRF.mark(self, newValue != nil)
            }
        }
    }
}
extension ASAuthorizationPlatformPublicKeyCredentialRegistration {
    public var g16_prf: CCPRFRegistrationOutput? { CCRegistrationPRF.unsupported(self) }
}
