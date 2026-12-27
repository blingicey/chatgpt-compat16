#if targetEnvironment(simulator)
import Foundation
import StoreKit

// Keep the StoreKit/SwiftUI SDK overlay out of the tab conformance tests.
// Product has no public initializer. This local value lives only inside the
// getter test. Decode the backing field using its own Decodable conformance,
// then require the runtime to confirm the full stored layout before casting.
// No catalog lookup, purchase, transaction, signed data or store session.
@_silgen_name("cc_test_library_cache")
private func ccLibraryCache(_ metadata: UnsafeRawPointer) -> UnsafeMutableRawPointer?

// On 16.4 the cache is followed by a trailing Optional<Image>. Use
// its actual installed type and .none, never guessed enum tag bytes.
private protocol CCEmptyProductImage {
    static var absent: Self { get }
}
extension Optional: CCEmptyProductImage {
    fileprivate static var absent: Self { .none }
}

private struct CCLocalProduct<Backing, ImageSlot> {
    let itemID = "local.fixture"
    let backing: Backing
    let lazyDataStorage: AnyObject
    let id = "local.fixture"
    let type = Product.ProductType.nonConsumable
    let displayName = "Sample"
    let description = "Local"
    let price = Decimal.zero
    let displayPrice = "0"
    let isFamilyShareable = false
    let subscription = Optional<Product.SubscriptionInfo>.none
    let priceLocaleStorage = Locale(identifier: "en_US")
    let image: ImageSlot
}

private func ccSweepProduct(_ trace: (String) -> Void) -> Product? {
    let fields = ccObservedFields(Product.self)
    guard (12...13).contains(fields.count), fields[0].0 == "itemID", fields[1].0 == "backing",
          let decoder = fields[1].2 as? any Decodable.Type, fields[2].0 == "lazyDataStorage",
          let cacheType = fields[2].2 as? AnyClass else { return nil }
    trace("cache metadata=\(String(reflecting: cacheType))")
    guard String(reflecting: cacheType).hasPrefix("Atomics.ManagedAtomicLazyReference<"),
          let object = ccLibraryCache(unsafeBitCast(cacheType, to: UnsafeRawPointer.self)) else { return nil }
    let cache: AnyObject = Unmanaged<AnyObject>.fromOpaque(object).takeRetainedValue()
    guard type(of: cache) == cacheType else { return nil }
    trace("cache initialized")
    func make<Backing: Decodable>(_ t: Backing.Type) -> Product? {
        guard let backing = try? JSONDecoder().decode(t, from: Data("{}".utf8)) else { return nil }
        func checked<ImageSlot>(_ slot: ImageSlot) -> Product? {
            typealias Local = CCLocalProduct<Backing, ImageSlot>
            let actual = ccObservedFields(Local.self)
            trace("local fields=\(actual.map { "\($0.0):\($0.2)@\($0.1)" })")
            // Void adds no storage to the 12-field layout.
            guard actual.count == 13, fields.count == 13 || ImageSlot.self == Void.self,
                  fields.indices.allSatisfy({ i in
                      fields[i].0 == actual[i].0 && fields[i].1 == actual[i].1 &&
                          (i == 2 ? actual[i].2 == AnyObject.self : fields[i].2 == actual[i].2)
                  }),
                  MemoryLayout<Local>.size == MemoryLayout<Product>.size,
                  MemoryLayout<Local>.stride == MemoryLayout<Product>.stride,
                  MemoryLayout<Local>.alignment == MemoryLayout<Product>.alignment else { return nil }
            let value = Local(backing: backing, lazyDataStorage: cache, image: slot)
            return unsafeBitCast(value, to: Product.self)
        }
        if fields.count == 12 { return checked(()) }
        guard let slotType = fields[12].2 as? any CCEmptyProductImage.Type else { return nil }
        func empty<Slot: CCEmptyProductImage>(_ type: Slot.Type) -> Product? { checked(Slot.absent) }
        return empty(slotType)
    }
    return make(decoder)
}

@MainActor @_optimize(none)
func ccCheckLibraryProduct(_ log: CCRoundLog) {
    log.trace("PurchaseIntent.product")
    if let product = ccSweepProduct(log.trace) {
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
