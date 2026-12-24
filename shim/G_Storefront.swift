import Foundation
import StoreKit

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
        return unsafeBitCast(record, to: Storefront.self)
    }
}
