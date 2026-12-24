import PassKit

// Only the unavailable(recurringTransaction) construction and setter are
// imported. Neither of these resilient enum types is present on iOS 16.
public enum CCApplePayLaterAvailability {
    public enum Reason { case recurringTransaction }
    case available
    case unavailable(Reason)
}
extension PKPaymentRequest {
    public var g16_applePayLaterAvailability: CCApplePayLaterAvailability {
        get { .unavailable(.recurringTransaction) }
        set {}
    }
}
extension PKMerchantCapability {
    public static var g16_capability3DS: Self { Self(rawValue: 1 << 0) }
}
