#if targetEnvironment(simulator) && CC_ABI_DIAGNOSTICS
@_spi(Reflection) import Swift
import Darwin
import SwiftUI
import StoreKit
import MapKit

private struct CCMapEntry: Identifiable {
    let id: Int
}

private func ccLayout<T>(_ type: T.Type) -> [Int] {
    [MemoryLayout<T>.size, MemoryLayout<T>.stride, MemoryLayout<T>.alignment]
}

@MainActor @_cdecl("cc_selftest_abi")
public func cc_selftest_abi() {
    let log = CCRoundLog("abi")
    @MainActor func match<A, B>(_ name: String, _ lhs: A.Type, _ rhs: B.Type) {
        let expected = ccLayout(lhs), actual = ccLayout(rhs)
        log.check(expected == actual, name, "\(expected)", "\(actual)")
    }

    // No storefront query or fabricated StoreKit transaction. Inspect field
    // metadata before relying on the tuple conversion in G_Storefront.swift.
    match("storeSize", (String, String).self, Storefront.self)
    var fields = [String]()
    let complete = _forEachField(of: Storefront.self) { field, offset, type, _ in
        if type == String.self { fields.append("\(String(cString: field))@\(offset)") }
        return true
    }
    log.check(complete && fields == ["countryCode@0", "id@16"], "storeFields",
              "countryCode@0,id@16", fields.joined(separator: ","))
    match("map", Map<_DefaultMapContent>.self, Map<CCMKContentView<Int, CCMKTuple<Int>>>.self)
    match("forEach", ForEach<[CCMapEntry], Int, EmptyView>.self, ForEach<[CCMapEntry], Int, CCMKTuple<Int>>.self)
    match("group", ThrowingTaskGroup<Void, any Error>.self, CCThrowingDiscardingTaskGroup<any Error>.self)
    match("border", ButtonBorderShape.self, G16BorderRenderer.self)

    // The async function pointer's second word is the required context size.
    let handle = UnsafeMutableRawPointer(bitPattern: -2)
    let required = dlsym(handle, "cc_next_isolation_implTu")?.load(fromByteOffset: 4, as: UInt32.self) ?? 0
    let provided = dlsym(handle, "$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTjTu")?
        .load(fromByteOffset: 4, as: UInt32.self) ?? 0
    log.check(required > 0 && provided >= required, "context", "0 < required <= provided", "\(required)/\(provided)")
    log.done()
}
#endif
