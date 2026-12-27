import StoreKit
import UIKit

extension Product.SubscriptionPeriod {
    public static var g16_monthly: Self {
        if #available(iOS 16.4, *) { return .monthly }
        return ccOS16Period(.month, 1)
    }
    public static var g16_yearly: Self {
        if #available(iOS 16.4, *) { return .yearly }
        return ccOS16Period(.year, 1)
    }
    public static var g16_everyTwoMonths: Self {
        if #available(iOS 16.4, *) { return .everyTwoMonths }
        return ccOS16Period(.month, 2)
    }
    public static var g16_everyThreeMonths: Self {
        if #available(iOS 16.4, *) { return .everyThreeMonths }
        return ccOS16Period(.month, 3)
    }
    public static var g16_everySixMonths: Self {
        if #available(iOS 16.4, *) { return .everySixMonths }
        return ccOS16Period(.month, 6)
    }
}

// Keep the 16.4 extension getter and property descriptor exported by the
// earlier profile build. Both apps bind PurchaseIntent.offer to the
// CCPurchaseIntent implementation, which also works before iOS 16.4.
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

// Retain the pre-merge extension's public getter and property descriptor.
// The 16.2 alias continues to target CCPurchaseIntent.offer.
@available(iOS 16.4, *)
extension PurchaseIntent {
    public var g16_offer: Product.SubscriptionOffer? { nil }
}
