#if targetEnvironment(simulator)
import Foundation

@_silgen_name("cc_round_witness")
private func ccRoundWitness(_ group: Int32, _ count: UnsafeMutablePointer<Int32>,
                            _ slots: UnsafeMutablePointer<Int32>) -> Int32

@MainActor @_cdecl("cc_selftest_witness")
public func cc_selftest_witness() {
    let log = CCRoundLog("witness")
    for (i, id) in ["generated", "buttonBorder", "exports"].enumerated() {
        var count: Int32 = 0, slots: Int32 = 0
        let failures = ccRoundWitness(Int32(i), &count, &slots)
        let minimum: Int32 = [2, 1, 28][i]
        log.check(failures == 0 && count >= minimum && slots > 0, id,
                  "tables>=\(minimum) valid", "tables=\(count) slots=\(slots) invalid=\(failures)")
    }
    log.done()
}
#endif
