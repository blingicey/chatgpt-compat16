#if targetEnvironment(simulator)
import Foundation

@_silgen_name("cc_round_witness")
private func ccRoundWitness(_ group: Int32, _ count: UnsafeMutablePointer<Int32>,
                            _ slots: UnsafeMutablePointer<Int32>) -> Int32

@MainActor @_cdecl("cc_selftest_witness")
public func cc_selftest_witness() {
    let log = CCRoundLog("witness")
    // 009_inventory has 4 + 1 generated tables and 72 public Swift WP
    // symbols (including aliases). A truncated traversal is a test failure.
    let groups: [(String, Int32)] = [("generated", 5), ("buttonBorder", 1), ("exports", 72)]
    DispatchQueue.global(qos: .userInitiated).async {
        let results = groups.indices.map { i -> (Int32, Int32, Int32) in
            var count: Int32 = 0, slots: Int32 = 0
            let failures = ccRoundWitness(Int32(i), &count, &slots)
            return (count, slots, failures)
        }
        DispatchQueue.main.async {
            for (i, group) in groups.enumerated() {
                let (id, minimum) = group
                let (count, slots, failures) = results[i]
                log.check(failures == 0 && count >= minimum && slots > 0, id,
                          "tables>=\(minimum) valid", "tables=\(count) slots=\(slots) invalid=\(failures)")
            }
            log.done()
        }
    }
}
#endif
