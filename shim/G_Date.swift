import Foundation

// Foundation.swiftinterface 192-244. Format a fixed event relative to the
// provided reference time, including when the reference is not Date.now.
public struct CCAnchoredRelativeFormatStyle: FormatStyle, Sendable {
    public var anchor: Date
    private var style: Date.RelativeFormatStyle

    public init(anchor: Date, presentation: Date.RelativeFormatStyle.Presentation,
                unitsStyle: Date.RelativeFormatStyle.UnitsStyle, locale: Locale,
                calendar: Calendar, capitalizationContext: FormatStyleCapitalizationContext) {
        self.anchor = anchor
        style = Date.RelativeFormatStyle(presentation: presentation, unitsStyle: unitsStyle,
                                        locale: locale, calendar: calendar,
                                        capitalizationContext: capitalizationContext)
    }

    public func format(_ input: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = style.locale
        f.calendar = style.calendar
        switch style.capitalizationContext {
        case .beginningOfSentence: f.formattingContext = .beginningOfSentence
        case .middleOfSentence: f.formattingContext = .middleOfSentence
        case .standalone: f.formattingContext = .standalone
        case .listItem: f.formattingContext = .listItem
        default: f.formattingContext = .unknown
        }
        f.dateTimeStyle = style.presentation == .named ? .named : .numeric
        if style.unitsStyle == .abbreviated { f.unitsStyle = .abbreviated }
        else if style.unitsStyle == .narrow { f.unitsStyle = .short }
        else if style.unitsStyle == .spellOut { f.unitsStyle = .spellOut }
        else { f.unitsStyle = .full }
        return f.localizedString(for: anchor, relativeTo: input)
    }

    public func locale(_ locale: Locale) -> Self {
        var copy = self
        copy.style.locale = locale
        return copy
    }
}

public struct CCAttributedDateStyle: FormatStyle, Sendable {
    let base: Date.FormatStyle
    public func format(_ value: Date) -> AttributedString { base.attributed.format(value) }
    public func locale(_ locale: Locale) -> Self { Self(base: base.locale(locale)) }
}

extension Date.FormatStyle {
    public var attributedStyle: CCAttributedDateStyle { CCAttributedDateStyle(base: self) }
}
