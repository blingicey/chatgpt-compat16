#if targetEnvironment(simulator)
import Foundation
import UIKit

@_silgen_name("cc_claudekit_methods")
private func ccClaudeKitMethods() -> Int32

private struct CCDecodedSample: DecodableWithConfiguration {
    typealias DecodingConfiguration = Int
    enum Keys: String, CodingKey { case rowCount }
    let count: Int
    init(from decoder: Decoder, configuration: Int) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        count = try values.decode(Int.self, forKey: .rowCount) + configuration
    }
}

private struct CCOptionalInset: CCUITraitDefinition {
    static let defaultValue: CGFloat? = nil
}
private enum CCSpacingName: String { case small, big }
private struct CCSpacingKey: CCUITraitDefinition {
    static let defaultValue = CCSpacingName.small
}

@MainActor @_cdecl("cc_selftest_claudekit")
public func cc_selftest_claudekit() {
    let log = CCRoundLog("claudekit")
    let methods = ccClaudeKitMethods()
    log.check(methods & 1 == 1, "detached", "nil outside window", "bits=\(methods)")
    log.check(methods & 2 == 2, "frame", "monotonic frame times", "bits=\(methods)")
    log.check(methods & 4 == 4, "region", "US", "bits=\(methods)")
    log.check(methods & 8 == 8, "undo", "getter installed", "bits=\(methods)")
    log.check(methods & 16 == 16, "constants", "button and strings", "bits=\(methods)")
    log.check(methods & 32 == 32, "gaming", "NSInteger argument, unsupported", "bits=\(methods)")
    log.check(methods & 64 == 64, "quantities", "12 distinct identifiers", "bits=\(methods)")
    log.check(methods & 128 == 128, "phases", "early and pre-commit phases", "bits=\(methods)")
    log.check(methods & 256 == 256, "spring", "velocity unchanged", "bits=\(methods)")
    log.check(methods & 512 == 512, "input", "text and accessibility APIs", "bits=\(methods)")
    log.check(methods & 1024 == 1024, "history", "undo and redo selectors", "bits=\(methods)")
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let data = Data(#"{"row_count":3}"#.utf8)
    let decoded = try? decoder.ccConfiguredDecode(CCDecodedSample.self, from: data, configuration: 4)
    log.check(decoded?.count == 7 && decoder.userInfo.isEmpty, "decode", "7, caller unchanged",
              "value=\(String(describing: decoded?.count)) keys=\(decoder.userInfo.count)")
    let invalid = try? decoder.ccConfiguredDecode(CCDecodedSample.self, from: Data("{}".utf8), configuration: 4)
    log.check(invalid == nil, "error", "bad input rejected", "accepted=\(invalid != nil)")

    let text = AttributedString("a\u{0301}😀")
    let scalars = text.unicodeScalars
    let n = scalars._distance(from: scalars.startIndex, to: scalars.endIndex)
    let full = scalars._index(scalars.startIndex, offsetBy: 3, limitedBy: scalars.endIndex)
    let past = scalars._index(scalars.startIndex, offsetBy: 4, limitedBy: scalars.endIndex)
    log.check(n == 3 && full == scalars.endIndex && past == nil, "scalars", "3 scalars, bound enforced",
              "n=\(n), full=\(full == scalars.endIndex) past=\(past == nil)")

    let tc = UITraitCollection(traitsFrom: [])
    let write: (inout any CCUIMutableTraits) -> Void = {
        $0[CCOptionalInset.self] = 4.25
        $0[CCSpacingKey.self] = .big
    }
    let copy = tc.modifyingTraits(write)
    log.check(tc[CCOptionalInset.self] == nil && copy[CCOptionalInset.self] == 4.25,
              "optional", "optional CGFloat retained", "\(String(describing: copy[CCOptionalInset.self]))")
    log.check(tc[CCSpacingKey.self] == .small && copy[CCSpacingKey.self] == .big,
              "raw", "raw representable retained", copy[CCSpacingKey.self].rawValue)
    let view = UIView()
    let layout = CCLayoutChanged(view), screen = CCScreenChanged(nil)
    log.check((layout.element as? UIView) === view && screen.element == nil, "accessibility",
              "element or nil", "layout=\(layout.element != nil) screen=\(screen.element != nil)")
    log.check(ccAnimatedImagesEnabled() == !UIAccessibility.isReduceMotionEnabled &&
              ccAnimatedImagesChange() == UIAccessibility.reduceMotionStatusDidChangeNotification,
              "motion", "mirrors Reduce Motion", "enabled=\(ccAnimatedImagesEnabled())")

    let t = Date(timeIntervalSinceReferenceDate: 720_000_000.5)
    func check<S: CCDiscreteFormatStyle>(_ style: S, _ name: String) where S.FormatInput == Date, S.FormatOutput == String {
        let earlier = style.discreteInput(before: t), later = style.discreteInput(after: t)
        let a = earlier.map { $0 < t && style.format($0) != style.format(t) } ?? false
        let b = later.map { $0 > t && style.format($0) != style.format(t) } ?? false
        let c = style.input(before: t).map { $0 < t } ?? false
        let d = style.input(after: t).map { $0 > t } ?? false
        log.check(a && b && c && d, name, "ordered inputs and two output changes",
                  "earlier=\(a) later=\(b) down=\(c) up=\(d)")
    }
    check(Date.FormatStyle().hour().minute().second(), "date")
    check(CCAnchoredRelativeFormatStyle(anchor: t.addingTimeInterval(2), allowedFields: [.second],
        presentation: .numeric, unitsStyle: .wide, locale: Locale(identifier: "en_US"),
        calendar: Calendar(identifier: .gregorian), capitalizationContext: .unknown), "anchored")
    ccFloorChecks(log)
    log.done()
}
#endif
