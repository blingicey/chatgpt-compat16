#if targetEnvironment(simulator)
import Foundation

@MainActor @_cdecl("cc_selftest_datecontext")
public func cc_selftest_datecontext() {
    let log = CCRoundLog("datecontext")
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let reference = Date(timeIntervalSince1970: 1_700_040_000)
    let event = reference.addingTimeInterval(86400)
    let locale = Locale(identifier: "en_US")
    let native = RelativeDateTimeFormatter()
    native.calendar = cal
    native.dateTimeStyle = .named
    native.locale = locale
    native.unitsStyle = .full
    let cases: [(String, FormatStyleCapitalizationContext, Formatter.Context)] = [
        ("start", .beginningOfSentence, .beginningOfSentence),
        ("middle", .middleOfSentence, .middleOfSentence),
        ("alone", .standalone, .standalone),
        ("list", .listItem, .listItem),
        ("unknown", .unknown, .unknown)
    ]
    var expected = Set<String>()
    for (name, context, mode) in cases {
        native.formattingContext = mode
        let target = native.localizedString(for: event, relativeTo: reference)
        expected.insert(target)
        let style = CCAnchoredRelativeFormatStyle(anchor: event, presentation: .named,
            unitsStyle: .wide, locale: locale, calendar: cal, capitalizationContext: context)
        let actual = style.format(reference)
        log.check(actual == target, name, target, actual)
    }
    log.check(expected.count >= 2, "control", "different capitalizations", "\(expected)")
    log.done()
}
#endif
