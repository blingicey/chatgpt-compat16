import StoreKit
import UIKit

// These getters are @backDeployed in the SDK, down to 16.4. Using distinct
// names here lets swiftc serialize the fallback bodies (unit + value).
@available(iOS 16.4, *)
extension Product.SubscriptionPeriod {
    public static var g16_monthly: Self { .monthly }
    public static var g16_yearly: Self { .yearly }
    public static var g16_everyTwoMonths: Self { .everyTwoMonths }
    public static var g16_everyThreeMonths: Self { .everyThreeMonths }
    public static var g16_everySixMonths: Self { .everySixMonths }
}

@available(iOS 16.4, *)
extension PurchaseIntent {
    public var g16_offer: Product.SubscriptionOffer? { nil }
}

extension StoreKit.Message.Reason {
    public static var g16_winBackOffer: Self { Self(rawValue: Int.max) }
}

extension Product.SubscriptionOffer.OfferType {
    public static var g16_winBack: Self { Self(rawValue: "GPTCompat16.UnsupportedWinBack") }
}

extension Product.PurchaseOption {
    // Recognizable locally only. It must never be sent to StoreKit as
    // a successful discount or silently turn into a full-price purchase.
    public static func g16_winBackOffer(_ offer: Product.SubscriptionOffer) -> Self {
        g16UnsupportedDiscount
    }
    fileprivate static var g16UnsupportedDiscount: Self {
        .custom(key: "GPTCompat16.UnsupportedWinBack", value: true)
    }
}

extension Product.SubscriptionInfo.Status {
    public static var g16_all: AsyncStream<(groupID: String, statuses: [Self])> {
        AsyncStream { $0.finish() }
    }
}

extension Product {
    @MainActor
    public func g16_purchase<S: UIScene>(confirmIn scene: S, options: Set<Product.PurchaseOption>)
        async throws -> Product.PurchaseResult {
        guard scene.activationState == .foregroundActive,
              !options.contains(.g16UnsupportedDiscount) else { return .userCancelled }
        return try await purchase(options: options)
    }
}
