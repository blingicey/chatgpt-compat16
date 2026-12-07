// Symbols module (iOS 17) stand-ins + Color.init(resolvable ShapeStyle). iOS 16 has no symbol effects, so
// symbol replace transitions degrade to an opacity cross-fade. Mapped by tools/aliases.py (SUBS: Symbols.*).
import SwiftUI
import UIKit

public struct CCSymbolEffectConfiguration: Hashable, Sendable { var kind: Int }

// SDK requirement order: Hashable, Sendable, configuration.
public protocol CCSymbolEffect: Hashable, Sendable {
    var configuration: CCSymbolEffectConfiguration { get }
}
// Must stay a marker protocol (as in the SDK): otherwise callers would pass one witness table too few.
@_marker public protocol CCContentTransitionSymbolEffect {}

public struct CCReplaceSymbolEffect: CCSymbolEffect, CCContentTransitionSymbolEffect {
    public init() {}
    public var configuration: CCSymbolEffectConfiguration { CCSymbolEffectConfiguration(kind: 1) }
}
public struct CCAutomaticSymbolEffect: CCSymbolEffect, CCContentTransitionSymbolEffect {
    public init() {}
    public var configuration: CCSymbolEffectConfiguration { CCSymbolEffectConfiguration(kind: 0) }
}
public struct CCSymbolEffectOptions: Hashable, Sendable {
    var speed: Double = 1
    public static var `default`: CCSymbolEffectOptions { CCSymbolEffectOptions() }
    public static func speed(_ speed: Double) -> CCSymbolEffectOptions { CCSymbolEffectOptions(speed: speed) }
}

extension ContentTransition {
    public static func symbolEffect<T>(_ effect: T, options: CCSymbolEffectOptions = .default) -> ContentTransition
        where T: CCContentTransitionSymbolEffect, T: CCSymbolEffect {
        return ContentTransition.opacity
    }
}

public struct CCUISymbolEffectCompletionContext {
    public var isFinished: Bool { true }
}

extension UIImageView {
    public func setSymbolImage<T>(_ image: UIImage, contentTransition: T, options: CCSymbolEffectOptions = .default,
                                  completion: ((CCUISymbolEffectCompletionContext) -> Void)? = nil)
        where T: CCContentTransitionSymbolEffect, T: CCSymbolEffect {
        UIView.transition(with: self, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction],
                          animations: { self.image = image },
                          completion: { _ in completion?(CCUISymbolEffectCompletionContext()) })
    }
}

// SwiftUI.Color.init<T: Hashable & ShapeStyle>(T) where T.Resolved == Color.Resolved (iOS 17). iOS 16's
// ShapeStyle has no resolve(in:) slot to call, so pick the colour out of the style's stored properties.
@_silgen_name("$s7SwiftUI5ColorVyACxcSHRzAA10ShapeStyleRzAC8ResolvedVAeaDPRtzlufC")
public func cc_Color_init_resolvableStyle<T: Hashable & ShapeStyle>(_ style: __owned T) -> Color {
    if let c = style as? Color { return c }
    for child in Mirror(reflecting: style).children {
        if let c = child.value as? Color { return c }
        if let u = child.value as? UIColor { return Color(uiColor: u) }
    }
    return Color.primary
}
