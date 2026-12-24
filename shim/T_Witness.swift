#if targetEnvironment(simulator)
import Foundation

@_silgen_name("cc_round_witness")
private func ccRoundWitness(_ group: Int32, _ count: UnsafeMutablePointer<Int32>,
                            _ slots: UnsafeMutablePointer<Int32>) -> Int32

@MainActor @_cdecl("cc_selftest_witness")
public func cc_selftest_witness() {
    let log = CCRoundLog("witness")
    // 050_conform on 16.4. The 72 public Swift WP names include aliases.
    // ButtonBorderShape now has a compiler Mc and a runtime-allocated WP.
    // A partially traversed protocol can still have a valid table header.
    let groups: [(String, Int32, Int32)] = [
        ("generated", 5, 20), ("buttonBorder", 1, 5), ("exports", 72, 379)
    ]
    DispatchQueue.global(qos: .userInitiated).async {
        let results = groups.indices.map { i -> (Int32, Int32, Int32) in
            var count: Int32 = 0, slots: Int32 = 0
            let failures = ccRoundWitness(Int32(i), &count, &slots)
            return (count, slots, failures)
        }
        DispatchQueue.main.async {
            for (i, group) in groups.enumerated() {
                let (id, minTables, minSlots) = group
                let (count, slots, failures) = results[i]
                log.check(failures == 0 && count >= minTables && slots >= minSlots, id,
                          "tables>=\(minTables) slots>=\(minSlots) valid",
                          "tables=\(count) slots=\(slots) invalid=\(failures)")
            }
            log.done()
        }
    }
}
#endif
