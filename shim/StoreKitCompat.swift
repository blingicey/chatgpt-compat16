// StoreKit iOS 17/18 additions used at launch. (aliased: StoreKit.Transaction.Reason -> CCTransactionReason)
import Foundation
import StoreKit

public struct CCTransactionReason: RawRepresentable, Equatable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static var purchase: CCTransactionReason { .init(rawValue: "PURCHASE") }
    public static var renewal: CCTransactionReason { .init(rawValue: "RENEWAL") }
}

extension Storefront {
    public var localeStorage: Locale { Locale.current }
}

extension Transaction {
    public var price: Decimal? { nil }
    public var currency: Locale.Currency? { nil }
    public var reason: CCTransactionReason { .purchase }
}
