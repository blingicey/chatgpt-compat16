#if targetEnvironment(simulator)
import Foundation

private final class CCArcFixture {}
@_silgen_name("cc_arc16_check")
private func ccArc16Check(_ object: UnsafeRawPointer, _ marker: UnsafeRawPointer,
                          _ out: UnsafeMutablePointer<UInt64>) -> Int32

@MainActor @_cdecl("cc_selftest_arc16")
public func cc_selftest_arc16() {
    let log = CCRoundLog("arc16")
    let a = CCArcFixture(), b = CCArcFixture()
    var out = [UInt64](repeating: 0, count: 6)
    let status = withExtendedLifetime((a, b)) {
        ccArc16Check(Unmanaged.passUnretained(a).toOpaque(), Unmanaged.passUnretained(b).toOpaque(), &out)
    }
    log.check(status == 0, "retain-release", "25 register pairs, balanced retain counts, retain result in x0",
              "status=\(status) native=\(out[5])")
    log.check(out[0] != 0 && out[0] == out[2] && (out[1] == 0 || out[1] == out[0]),
              "immortal", "absolute value matches system empty array header and export when present",
              "ours=\(String(out[0], radix: 16)) system=\(String(out[1], radix: 16)) empty=\(String(out[2], radix: 16))")
    log.check(out[4] == 1, "verboseAbort", "entry exported (not invoked)", "native=\(out[3])")
    log.done()
}
#endif
