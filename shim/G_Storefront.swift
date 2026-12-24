import Foundation
import StoreKit

@_silgen_name("gptc_logc")
private func ccLogStorefront(_ line: UnsafePointer<CChar>)

private typealias CCStorefrontPair = (String, String)

private func ccStorefrontCompatible(size: Int, stride: Int, alignment: Int) -> Bool {
    size == MemoryLayout<CCStorefrontPair>.size &&
        stride == MemoryLayout<CCStorefrontPair>.stride &&
        alignment == MemoryLayout<CCStorefrontPair>.alignment
}

private func ccStorefrontValue(_ record: CCStorefrontPair, size: Int, stride: Int, alignment: Int,
                               fallback: () -> Storefront?) -> Storefront? {
    guard ccStorefrontCompatible(size: size, stride: stride, alignment: alignment) else {
        return fallback()
    }
    return unsafeBitCast(record, to: Storefront.self)
}

private final class CCStorefrontCache: @unchecked Sendable {
    static let shared = CCStorefrontCache()
    private let lock = NSLock()
    private var value: Storefront?

    func save(_ current: Storefront?) {
        lock.lock()
        value = current
        lock.unlock()
    }

    func read() -> Storefront? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

#if !targetEnvironment(simulator)
// Keep StoreKit completely idle on the normal 16.x layout. Only a runtime
// incompatible with the transaction tuple requires a native fallback value.
@_cdecl("cc_prime_storefront")
public func ccPrimeStorefront() {
    if #available(iOS 17, *) { return }
    guard !ccStorefrontCompatible(size: MemoryLayout<Storefront>.size,
                                 stride: MemoryLayout<Storefront>.stride,
                                 alignment: MemoryLayout<Storefront>.alignment) else { return }
    ccLogStorefront("Storefront layout incompatible; prefetching current storefront")
    Task.detached {
        let current = await Storefront.current
        CCStorefrontCache.shared.save(current)
        if current == nil { ccLogStorefront("Storefront.current unavailable") }
    }
}
#endif

#if targetEnvironment(simulator)
// Keep StoreKit and SwiftUI imports in separate files. Their SDK overlay
// adds an unrelated Never._IdentifiedView associated type.
@MainActor func ccRoundStorefront(_ log: CCRoundLog) {
    let actual = [MemoryLayout<Storefront>.size, MemoryLayout<Storefront>.stride,
                  MemoryLayout<Storefront>.alignment]
    log.check(actual == [32, 32, 8], "storeSize", "[32,32,8]", "\(actual)")
    let fields = ccObservedFields(Storefront.self).filter { $0.2 == String.self }
        .map { "\($0.0)@\($0.1)" }
    log.check(fields == ["countryCode@0", "id@16"], "storeFields",
              "countryCode@0,id@16", fields.joined(separator: ","))
    // Synthetic layout mismatches on a verified host exercise rejection
    // without changing StoreKit metadata or requesting a real storefront.
    if actual == [32, 32, 8], fields == ["countryCode@0", "id@16"] {
        let pair = ("XXX", String(repeating: "9", count: 64))
        let ok = ccStorefrontValue(pair, size: 32, stride: 32, alignment: 8) { nil }
        log.check(ok?.countryCode == pair.0 && ok?.id == pair.1, "storeValue", "both strings", "value=\(ok != nil)")
        var called = 0, matched = true
        for (size, stride, alignment) in [(40, 40, 8), (32, 40, 8), (32, 32, 16)] {
            let recovered = ccStorefrontValue(("YYY", ""), size: size, stride: stride, alignment: alignment) {
                called += 1
                return ok
            }
            if recovered?.id != pair.1 { matched = false }
        }
        log.check(called == 3 && matched, "storeFallback", "three checked fallbacks", "calls=\(called)")
        let unavailable = ccStorefrontValue(pair, size: 24, stride: 24, alignment: 8) { nil }
        log.check(unavailable == nil, "storeUnavailable", "no invalid cast", "nil=\(unavailable == nil)")
    }
}
#endif

extension StoreKit.Transaction {
    // The iOS 16 SDK exposes getters but no public initializer, and
    // Storefront.current is asynchronous and refers to the current user.
    // Use the transaction's own storefront fields instead. StoreKit 1330:
    // countryCode:String, id:String; localeStorage was added in 17.
    public var g16_storefront: Storefront {
        if #available(iOS 17, *) { return self.storefront }
        let fields = (try? JSONSerialization.jsonObject(with: jsonRepresentation)) as? [String: Any]
        let country = fields?["storefront"] as? String ?? storefrontCountryCode
        let code = fields?["storefrontId"] as? String
            ?? (fields?["storefrontId"] as? NSNumber)?.stringValue ?? ""
        // The shape assumption here is specifically for StoreKit 16.x.
        // Preserve ownership of both Strings, including out-of-line values.
        let record = (country, code)
        let value = ccStorefrontValue(record, size: MemoryLayout<Storefront>.size,
                                      stride: MemoryLayout<Storefront>.stride,
                                      alignment: MemoryLayout<Storefront>.alignment) {
            let cached = CCStorefrontCache.shared.read()
            if cached != nil { ccLogStorefront("Storefront layout mismatch; using current storefront") }
            return cached
        }
        guard let value else {
            // This ABI requires an initialized, nonoptional Storefront. There
            // is no public constructor. Never return uninitialized metadata
            // or block this caller indefinitely waiting for StoreKit.
            ccLogStorefront("Storefront layout mismatch and no valid fallback")
            preconditionFailure("No compatible Storefront value")
        }
        return value
    }
}
