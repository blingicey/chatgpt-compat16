import Foundation
import UIKit

// Foundation.swiftinterface 10765. Keep the order of the four requirements:
// the client calls both dispatch thunks and its own witness implementations.
public protocol CCDiscreteFormatStyle<FormatInput, FormatOutput>: FormatStyle {
    func discreteInput(before input: FormatInput) -> FormatInput?
    func discreteInput(after input: FormatInput) -> FormatInput?
    func input(before input: FormatInput) -> FormatInput?
    func input(after input: FormatInput) -> FormatInput?
}

extension CCDiscreteFormatStyle where FormatInput == Date {
    public func input(before input: Date) -> Date? {
        let t = input.timeIntervalSinceReferenceDate.nextDown
        return t.isFinite ? Date(timeIntervalSinceReferenceDate: t) : nil
    }
    public func input(after input: Date) -> Date? {
        let t = input.timeIntervalSinceReferenceDate.nextUp
        return t.isFinite ? Date(timeIntervalSinceReferenceDate: t) : nil
    }
}

// iOS 16 has no schedule for the next localized output. Bracket a change in
// the requested direction, then refine it to ~1 ms. Periodic formats may
// skip a change. Cap the work for constant formats and dates out of range.
private func ccDateChange(_ date: Date, _ sign: Double, _ format: (Date) -> String) -> Date? {
    guard date.timeIntervalSinceReferenceDate.isFinite else { return nil }
    let initial = format(date)
    var low = 0.0, high = 0.25
    for _ in 0..<29 {
        if format(date.addingTimeInterval(high * sign)) != initial {
            while high - low > 0.001 {
                let mid = (high + low) / 2
                if format(date.addingTimeInterval(mid * sign)) == initial { low = mid }
                else { high = mid }
            }
            return date.addingTimeInterval(high * sign)
        }
        low = high
        high *= 2
    }
    return nil
}

extension Date.FormatStyle: CCDiscreteFormatStyle {
    public func discreteInput(before input: Date) -> Date? { ccDateChange(input, -1, format) }
    public func discreteInput(after input: Date) -> Date? { ccDateChange(input, 1, format) }
}

extension CCAnchoredRelativeFormatStyle: CCDiscreteFormatStyle {
    public func discreteInput(before input: Date) -> Date? { ccDateChange(input, -1, format) }
    public func discreteInput(after input: Date) -> Date? { ccDateChange(input, 1, format) }

    // RelativeDateTimeFormatter (G_Date.swift) selects its own units on 16.
    public init(anchor: Date, allowedFields: Set<Date.ComponentsFormatStyle.Field>,
                presentation: Date.RelativeFormatStyle.Presentation,
                unitsStyle: Date.RelativeFormatStyle.UnitsStyle, locale: Locale,
                calendar: Calendar, capitalizationContext: FormatStyleCapitalizationContext) {
        self.init(anchor: anchor, presentation: presentation, unitsStyle: unitsStyle,
                  locale: locale, calendar: calendar, capitalizationContext: capitalizationContext)
    }
}

extension FloatingPointFormatStyle.Currency {
    // Keep code, locale and precision. The 16 currency style has no notation option.
    public func g16_notation(_ notation: NumberFormatStyleConfiguration.Notation) -> Self { self }
}

extension AttributedString.UnicodeScalarView {
    public func _index(_ i: AttributedString.Index, offsetBy distance: Int,
                       limitedBy limit: AttributedString.Index) -> AttributedString.Index? {
        index(i, offsetBy: distance, limitedBy: limit)
    }
    public func _distance(from start: AttributedString.Index, to end: AttributedString.Index) -> Int {
        distance(from: start, to: end)
    }
}

// Pass a configuration to a Decodable adapter without mutating the caller's
// decoder or sharing state between simultaneous or reentrant decodes.
private let ccConfigurationKey = CodingUserInfoKey(rawValue: "GPTCompat16.decode.configuration")!
private struct CCConfiguration<C>: @unchecked Sendable { let value: C }
private struct CCConfigured<T: DecodableWithConfiguration>: Decodable {
    let value: T
    init(from decoder: Decoder) throws {
        guard let box = decoder.userInfo[ccConfigurationKey] as? CCConfiguration<T.DecodingConfiguration> else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                     debugDescription: "Missing decode configuration"))
        }
        value = try T(from: decoder, configuration: box.value)
    }
}

extension JSONDecoder {
    // The imported entry is a class dispatch thunk. iOS 16 has no matching
    // vtable slot. Use the instance's settings on a fresh base decoder.
    @_silgen_name("$s10Foundation11JSONDecoderC6decode_4from13configurationxxm_AA4DataV21DecodingConfigurationQztKAA013DecodableWithH0RzlFTj")
    public func ccConfiguredDecode<T: DecodableWithConfiguration>(_ type: T.Type, from data: Data,
                                                                  configuration: T.DecodingConfiguration) throws -> T {
        let copy = JSONDecoder()
        copy.dateDecodingStrategy = dateDecodingStrategy
        copy.dataDecodingStrategy = dataDecodingStrategy
        copy.keyDecodingStrategy = keyDecodingStrategy
        copy.nonConformingFloatDecodingStrategy = nonConformingFloatDecodingStrategy
        copy.allowsJSON5 = allowsJSON5
        copy.assumesTopLevelDictionary = assumesTopLevelDictionary
        copy.userInfo = userInfo
        copy.userInfo[ccConfigurationKey] = CCConfiguration(value: configuration)
        return try copy.decode(CCConfigured<T>.self, from: data).value
    }
}

// UIKit.swiftinterface 535, 589. Both are resilient, stateless definitions.
@available(iOS 17, *)
public struct CCUITraitActiveAppearance: CCUITraitDefinition {
    public static let defaultValue: UIUserInterfaceActiveAppearance = .unspecified
}
@available(iOS 17, *)
public struct CCUITraitSceneCaptureState: CCUITraitDefinition {
    public static let defaultValue: UISceneCaptureState = .unspecified
}

extension UITraitCollection {
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == CGFloat? {
        ccValue(trait)
    }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value: RawRepresentable {
        ccValue(trait)
    }
}

private var ccSceneTokensKey: UInt8 = 0
@MainActor private final class CCSceneTraitToken: NSObject {
    weak var scene: UIWindowScene?
    var previous: UITraitCollection
    let keys: Set<ObjectIdentifier>
    let callback: (UIWindowScene, UITraitCollection) -> Void

    init(scene: UIWindowScene, keys: Set<ObjectIdentifier>,
         callback: @escaping (UIWindowScene, UITraitCollection) -> Void) {
        self.scene = scene
        self.keys = keys
        previous = scene.traitCollection
        self.callback = callback
        super.init()
        let center = NotificationCenter.default
        for name in [UIScene.didActivateNotification, UIScene.willEnterForegroundNotification] {
            center.addObserver(self, selector: #selector(refresh), name: name, object: scene)
        }
        for name in [UIContentSizeCategory.didChangeNotification, UIAccessibility.darkerSystemColorsStatusDidChangeNotification] {
            center.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
    }

    @objc private func refresh(_ note: Notification) {
        guard let scene = scene else { return }
        let old = previous, next = scene.traitCollection
        previous = next
        func changed<T: CCUITraitDefinition>(_ key: T.Type) -> Bool where T.Value: Equatable {
            keys.contains(ObjectIdentifier(key)) && old.ccValue(key) != next.ccValue(key)
        }
        if changed(CCUITraitUserInterfaceStyle.self) || changed(CCUITraitPreferredContentSizeCategory.self)
            || changed(CCUITraitAccessibilityContrast.self) || changed(CCUITraitLegibilityWeight.self)
            || changed(CCUITraitHorizontalSizeClass.self) || changed(CCUITraitVerticalSizeClass.self)
            || changed(CCUITraitDisplayScale.self) || changed(CCUITraitLayoutDirection.self) {
            callback(scene, old)
        }
    }
}

@available(iOS 17, *)
extension UIWindowScene {
    // Only reevaluate on existing scene / accessibility notifications.
    // No UIKit 16 change callback exists for arbitrary scene traits.
    public func registerForTraitChanges<TE: UITraitEnvironment>(_ traits: [any CCUITraitDefinition.Type],
        handler: @escaping (TE, UITraitCollection) -> Void) -> any UITraitChangeRegistration {
        let token = CCSceneTraitToken(scene: self, keys: Set(traits.map { ObjectIdentifier($0) })) { scene, old in
            if let owner = scene as? TE { handler(owner, old) }
        }
        let list = objc_getAssociatedObject(self, &ccSceneTokensKey) as? NSMutableArray ?? NSMutableArray()
        list.add(token)
        objc_setAssociatedObject(self, &ccSceneTokensKey, list, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return unsafeBitCast(token, to: (any UITraitChangeRegistration).self)
    }
}

public struct CCLayoutChanged: CC_AccessibilityNotifications {
    public typealias _Info = Any?
    let element: Any?
    public init(_ element: Any? = nil) { self.element = element }
}
public struct CCScreenChanged: CC_AccessibilityNotifications {
    public typealias _Info = Any?
    let element: Any?
    public init(_ element: Any? = nil) { self.element = element }
}

extension CC_AccessibilityNotifications {
    // Clients call the protocol extension directly (PAAE), not a witness.
    // Preserve the existing CCAnnouncement path while also routing layout
    // and screen changes. A direct export takes priority over aliasing.
    @_silgen_name("$s13Accessibility01_A13NotificationsPAAE4postyyF")
    public func ccPostAccessibleChange() {
        if let layout = self as? CCLayoutChanged {
            DispatchQueue.main.async { UIAccessibility.post(notification: .layoutChanged, argument: layout.element) }
        } else if let screen = self as? CCScreenChanged {
            DispatchQueue.main.async { UIAccessibility.post(notification: .screenChanged, argument: screen.element) }
        } else {
            self.post()
        }
    }
}

// Reduce Motion is the nearest device preference on iOS 16.
@_silgen_name("$sSo21AccessibilitySettingsV0A0E21animatedImagesEnabledSbvgZ")
public func ccAnimatedImagesEnabled() -> Bool { !UIAccessibility.isReduceMotionEnabled }

@_silgen_name("$sSo21AccessibilitySettingsV0A0E42animatedImagesEnabledDidChangeNotificationSo18NSNotificationNameavgZ")
public func ccAnimatedImagesChange() -> Notification.Name { UIAccessibility.reduceMotionStatusDidChangeNotification }
