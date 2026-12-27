#if targetEnvironment(simulator)
import AppIntents
import Darwin
import Foundation

private struct CCSummaryEntity: TransientAppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Local item" }
    var displayRepresentation: DisplayRepresentation { "Item" }
}

private struct CCSummaryIntent: AppIntent {
    static var title: LocalizedStringResource { "Local summary" }
    @Parameter(title: "Item", requestDisambiguationDialog: nil) var item: CCSummaryEntity?
    func perform() async throws -> some IntentResult { .result() }
}

// Newer AppIntents also exports this symbol. Verify that the compat
// library itself supplies it, even in hosts where the system has both.
private func ccSummaryAliasIsLocal() -> Bool {
    let symbol = "$s10AppIntents29ParameterSummaryWhenConditionV_10identifier__9otherwiseACyxq_q0_Gs7KeyPathCyxqd__G_AA24StringComparisonOperatorOSSq_yXEq0_yXEtcAA14AnyIntentValueRd__AA0A6Entity0P0_0P4TypeRPd__lufC"
    var own = Dl_info(), resolved = Dl_info()
    guard let entry = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "cc_selftest_claudesummary"),
          dladdr(entry, &own) != 0, let path = own.dli_fname,
          let handle = dlopen(path, RTLD_NOLOAD | RTLD_NOW) else { return false }
    defer { dlclose(handle) }
    guard let address = dlsym(handle, symbol), dladdr(address, &resolved) != 0 else { return false }
    return own.dli_fbase == resolved.dli_fbase
}

@MainActor @_cdecl("cc_selftest_claudesummary")
public func cc_selftest_claudesummary() {
    let log = CCRoundLog("claudesummary")
    let local = ccSummaryAliasIsLocal()
    log.check(local, "summary.alias", "local export", "local=\(local)")
    typealias Branch = IntentParameterSummary<CCSummaryIntent>
    typealias Condition = ParameterSummaryWhenCondition<CCSummaryIntent, Branch, Branch>
    // MAIN +3093fe0 passes a nested condition builder (+30940cc).
    // Give the two branches different concrete types and witnesses.
    typealias Nested = ParameterSummaryWhenCondition<CCSummaryIntent, Branch, Condition>
    let operators: [StringComparisonOperator] = [.contains, .doesNotContain, .hasPrefix, .hasSuffix]
    for (i, op) in operators.enumerated() {
        var matches = 0, others = 0, innerMatch = 0, innerOther = 0
        let condition = Nested(\CCSummaryIntent.$item, g16_identifier: op, "local", {
            matches += 1
            return Branch("Matched")
        }, otherwise: {
            others += 1
            return Condition(\CCSummaryIntent.$item, g16_identifier: .contains, "#", {
                innerMatch += 1
                return Branch("Matched within other")
            }, otherwise: {
                innerOther += 1
                return Branch("Other")
            })
        })
        withExtendedLifetime(condition) {
            log.check(matches == 1 && others == 1 && innerMatch == 1 && innerOther == 1,
                      "summary.operator.\(i)", "all four builders once",
                      "outer=\(matches),\(others) inner=\(innerMatch),\(innerOther)")
        }
    }
    log.done()
}
#endif
