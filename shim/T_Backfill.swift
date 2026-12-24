#if targetEnvironment(simulator)
import Foundation

@_silgen_name("cc_round_convolution") private func ccRoundConvolution() -> Int32
@_silgen_name("cc_round_bigint") private func ccRoundBigInt() -> Int32

// Keep only 64-bit fields in the test fixture. iOS 16 has no Int128 type
// metadata. Call the shim's exact container overloads without boxing Int128.
@available(iOS 18, *)
private struct CCTestNumber: Codable {
    var low: Int64
    var high: Int64
    init(_ lo: Int64, _ hi: Int64) { low = lo; high = hi }
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let n = try container.g16_decode(Int128.self)
        (low, high) = unsafeBitCast(n, to: (Int64, Int64).self)
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.g16_encode(Int128(_low: UInt64(bitPattern: low), _high: high))
    }
}

@available(iOS 18, *)
@MainActor @_cdecl("cc_selftest_backfill")
public func cc_selftest_backfill() {
    let log = CCRoundLog("backfill")
    var ranges = CCRangeSet(40..<45)
    for r in [15..<20, 4..<10, 10..<16, 42..<47, 14..<14] {
        ranges._ranges._insert(contentsOf: r)
    }
    let unchanged = !ranges._ranges._insert(contentsOf: 5..<8)
    let merged = Array(ranges.ranges)
    log.check(unchanged && merged == [4..<20, 40..<47], "insert", "[4..<20,40..<47]", "\(merged)")
    let common = Array(ranges.intersection(CCRangeSet(9..<43)).ranges)
    log.check(common == [9..<20, 40..<43], "intersect", "[9..<20,40..<43]", "\(common)")

    do {
        var passed = 0
        for low in [Int64.min, -1, 0, Int64.max] {
            let number = CCTestNumber(low, low < 0 ? -1 : 0)
            let data = try JSONEncoder().encode(number)
            let copy = try JSONDecoder().decode(CCTestNumber.self, from: data)
            if copy.low == low && copy.high == number.high &&
                String(data: data, encoding: .utf8) == String(low) { passed += 1 }
        }
        log.check(passed == 4, "int128", "4", "\(passed)")
    } catch { log.check(false, "int128", "round trip", "threw") }
    var refused = false
    do { _ = try JSONEncoder().encode(CCTestNumber(0, 1)) }
    catch EncodingError.invalidValue { refused = true }
    catch {}
    log.check(refused, "overflow", "EncodingError.invalidValue", "\(refused)")

    let reference = Date(timeIntervalSince1970: 1_000_000)
    let relative = CCAnchoredRelativeFormatStyle(anchor: reference.addingTimeInterval(7200),
        presentation: .numeric, unitsStyle: .wide, locale: Locale(identifier: "en_US"),
        calendar: Calendar(identifier: .gregorian), capitalizationContext: .unknown)
    let result = relative.format(reference)
    log.check(result.contains("2") && result.contains("hour"), "relative", "2 hours", result)

    DispatchQueue.global(qos: .userInitiated).async {
        let mismatches = ccRoundConvolution()
        let js = ccRoundBigInt()
        DispatchQueue.main.async {
            log.check(mismatches == 0, "vImage", "0 differences", "\(mismatches)")
            log.check(js == 7, "bigint", "7", "\(js)")
            log.done()
        }
    }
}
#endif
