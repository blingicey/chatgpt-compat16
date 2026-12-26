#if targetEnvironment(simulator)
import AppIntents
import Darwin
import Foundation
import StoreKit

private struct CCOS16FixtureIntent: CCForegroundContinuableIntent {
    static var title: LocalizedStringResource { "Foreground test" }
    func perform() async throws -> some IntentResult { .result() }
}

// Go through the protocol witness used by the app. A finished iterator
// must also stay finished on a second call.
@inline(never)
private func ccOS16Finished<S: AsyncSequence>(_ sequence: S) async throws -> Bool
    where S.Element == CCPurchaseIntent {
    var iterator = sequence.makeAsyncIterator()
    let first = try await iterator.next()
    let second = try await iterator.next()
    return first == nil && second == nil
}

// Lookup must stay in this image on both OS versions. Global lookup can
// succeed through Apple's exports on 16.4 even with a broken alias list.
private func ccOS16IntentAliases() -> [String] {
    var own = Dl_info()
    guard let here = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "cc_selftest_os16intents"),
          dladdr(here, &own) != 0, let path = own.dli_fname,
          let handle = dlopen(path, RTLD_NOW | RTLD_NOLOAD) else { return ["no handle"] }
    defer { dlclose(handle) }
    let purchase = "$s8StoreKit14PurchaseIntentV"
    let foreground = "$s10AppIntents27ForegroundContinuableIntent"
    let request = foreground + "PAAE019requestToContinueInC0_12continuationqd__AA0E6DialogVSg_qd__yYaKScMYcXEtYaKs8SendableRd__lF"
    let names = ["Ma", "Mn", "SQAAMc", "0C7IntentsVMa", "0C7IntentsVMn", "0C7IntentsVSciAAMc",
                 "2idSSvg", "7intentsAC0C7IntentsVvgZ", "7productAA7ProductVvg",
                 "5offerAA7ProductV17SubscriptionOfferVSgvg"].map { purchase + $0 }
        + ["$s8StoreKit7MessageV6ReasonV12billingIssueAEvgZ", foreground + "Mp",
           foreground + "PAA0aE0Tb", request, request + "Tu"]
    return names.filter { name in
        var found = Dl_info()
        guard let symbol = dlsym(handle, name), dladdr(symbol, &found) != 0 else { return true }
        return found.dli_fbase != own.dli_fbase
    }
}

@MainActor @_cdecl("cc_selftest_os16intents")
public func cc_selftest_os16intents() {
    let log = CCRoundLog("os16intents")
    typealias Reason = StoreKit.Message.Reason
    let billing = Reason.g16_billingIssue
    let known: [Reason] = [.generic, .priceIncreaseConsent, .g16_winBackOffer]
    log.check(!known.contains(billing), "billing", "distinct local reason", "raw=\(billing.rawValue)")

    let missing = ccOS16IntentAliases()
    log.check(missing.isEmpty, "exports", "all 15 aliases local", "missing=\(missing)")

    typealias Period = Product.SubscriptionPeriod
    let fields = ccObservedFields(Period.self).map { "\($0.0)@\($0.1)" }
    if Period.ccVerifiedPeriod(.month, 1) == nil {
        log.check(false, "layout", "two fields, Unit and Int", fields.joined(separator: ","))
    } else {
        log.check(true, "layout", "two fields, Unit and Int", fields.joined(separator: ","))
        let periods: [(Period, Period.Unit, Int)] = [
            (.g16_monthly, .month, 1), (.g16_everyTwoMonths, .month, 2),
            (.g16_everyThreeMonths, .month, 3), (.g16_everySixMonths, .month, 6),
            (.g16_yearly, .year, 1)
        ]
        for (period, unit, value) in periods {
            let legacy = Period.ccOS16Period(unit, value)
            log.check(period.unit == unit && period.value == value && legacy == period,
                      "period.\(unit).\(value)", "matching unit and duration",
                      "actual=\(period.unit).\(period.value) legacy=\(legacy == period)")
        }
    }

    Task { @MainActor in
        let empty = try? await ccOS16Finished(CCPurchaseIntent.intents)
        log.check(empty == true, "sequence", "empty twice", "finished=\(empty == true)")
        var calls = 0
        var cancelled = false
        do {
            _ = try await CCOS16FixtureIntent().requestToContinueInForeground(nil) {
                calls += 1
                return 1
            }
        } catch is CancellationError { cancelled = true }
        catch {}
        log.check(cancelled && calls == 0, "foreground", "cancelled without executing",
                  "cancelled=\(cancelled) calls=\(calls)")
        log.done()
    }
}
#endif
