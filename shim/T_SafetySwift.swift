#if targetEnvironment(simulator)
import Foundation

// The compiler must emit ObjC dispatch to an unimplemented method. A
// performSelector test alone only exercises the caller in Foundation.
@objc(CCSwiftSafetyReceiver)
private final class CCSwiftSafetyReceiver: NSObject {
    @NSManaged @objc(cc_missingSafetyScalar) func missingScalar() -> Int
}

@_cdecl("cc_safety_swift_message")
public func ccSafetySwiftMessage() -> Int32 {
    let receiver = CCSwiftSafetyReceiver()
    let selector = NSSelectorFromString("cc_missingSafetyScalar")
    guard !receiver.responds(to: selector), receiver.missingScalar() == 0 else { return 0 }
    return receiver.responds(to: selector) ? 0 : 1
}
#endif
