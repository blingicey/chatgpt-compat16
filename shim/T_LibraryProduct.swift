#if targetEnvironment(simulator)
import Foundation
import StoreKit

// Keep the StoreKit/SwiftUI SDK overlay out of the tab conformance tests.
// Product has no public initializer. This local value lives only inside the
// getter test. Decode the backing field using its own Decodable conformance,
// then require the runtime to confirm the full tuple layout before casting.
// No catalog lookup, purchase, transaction, signed data or store session.
private func ccSweepProduct() -> Product? {
    let fields = ccObservedFields(Product.self)
    guard let first = fields.first, first.0 == "backing",
          let decoder = first.2 as? any Decodable.Type else { return nil }
    func make<Backing: Decodable>(_ t: Backing.Type) -> Product? {
        guard let backing = try? JSONDecoder().decode(t, from: Data("{}".utf8)) else { return nil }
        let value = (backing, "local.fixture", Product.ProductType.nonConsumable, "Sample", "Local",
                     Decimal.zero, "0", false, Optional<Product.SubscriptionInfo>.none,
                     Locale(identifier: "en_US"))
        func checked<T>(_ tuple: T) -> Product? {
            let actual = ccObservedFields(T.self)
            guard fields.count == actual.count,
                  zip(fields, actual).allSatisfy({ $0.0.1 == $0.1.1 && $0.0.2 == $0.1.2 }),
                  MemoryLayout<T>.size == MemoryLayout<Product>.size,
                  MemoryLayout<T>.stride == MemoryLayout<Product>.stride,
                  MemoryLayout<T>.alignment == MemoryLayout<Product>.alignment else { return nil }
            return unsafeBitCast(tuple, to: Product.self)
        }
        return checked(value)
    }
    return make(decoder)
}

@MainActor @_optimize(none)
func ccCheckLibraryProduct(_ log: CCRoundLog) {
    log.trace("PurchaseIntent.product")
    if let product = ccSweepProduct() {
        let intent = CCPurchaseIntent(product: product)
        let copy = CCPurchaseIntent(product: intent.product)
        log.check(intent == copy && intent.id == "local.fixture" && copy.product.id == intent.id && copy.offer == nil,
                  "purchase", "local value round-trips", "equal=\(intent == copy) offer=\(copy.offer != nil)")
    } else {
        let shape = ccObservedFields(Product.self).map { "\($0.0):\($0.2)@\($0.1)" }
        log.check(false, "purchase", "verified layout for local test", "\(shape)")
    }
}
#endif
