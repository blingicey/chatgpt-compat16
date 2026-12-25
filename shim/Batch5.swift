// Batch 5: stdlib / Foundation / Accessibility / SwiftUI pieces the chat flow is likely to touch.
import Foundation
import SwiftUI
import UIKit

// MARK: - Swift stdlib (5.9 / 6.0 entry points iOS 16 lacks)

extension AsyncThrowingStream {
    public static func makeStream(of elementType: Element.Type = Element.self,
                                  throwing failureType: Failure.Type = Failure.self,
                                  bufferingPolicy limit: AsyncThrowingStream<Element, Failure>.Continuation.BufferingPolicy = .unbounded)
        -> (stream: AsyncThrowingStream<Element, Failure>, continuation: AsyncThrowingStream<Element, Failure>.Continuation)
        where Failure == Error {
        var c: AsyncThrowingStream<Element, Failure>.Continuation!
        let s = AsyncThrowingStream<Element, Failure>(bufferingPolicy: limit) { c = $0 }
        return (s, c)
    }
}

extension String {
    public static func _validate<Encoding: Unicode.Encoding>(_ input: UnsafeBufferPointer<Encoding.CodeUnit>, as encoding: Encoding.Type) -> String? {
        var scalars = String.UnicodeScalarView()
        let hadError = transcode(input.makeIterator(), from: encoding, to: UTF32.self, stoppingOnError: true) { u in
            if let s = Unicode.Scalar(u) { scalars.append(s) }
        }
        return hadError ? nil : String(scalars)
    }

    // Foundation (iOS 17): String(attributedString.characters) inlines to this.
    public init(_characters: AttributedString.CharacterView) {
        var s = ""
        for c in _characters { s.append(c) }
        self = s
    }
}

// MARK: - AttributedString.CharacterView (iOS 17 @usableFromInline entry points)
// The public count / index(_:offsetBy:) / distance are @_alwaysEmitIntoClient with an iOS 17 check; compiled
// here for iOS 16 they take the _default* path, so calling them does not loop back into these.

extension AttributedString.CharacterView {
    public var _count: Int { count }
    public func _index(_ i: AttributedString.Index, offsetBy distance: Int) -> AttributedString.Index {
        index(i, offsetBy: distance)
    }
    public func _index(_ i: AttributedString.Index, offsetBy distance: Int, limitedBy limit: AttributedString.Index) -> AttributedString.Index? {
        index(i, offsetBy: distance, limitedBy: limit)
    }
    public func _distance(from start: AttributedString.Index, to end: AttributedString.Index) -> Int {
        distance(from: start, to: end)
    }
}

// MARK: - Accessibility (iOS 17): AccessibilityNotification.Announcement(...).post()

public protocol CC_AccessibilityNotifications {
    associatedtype _Info
    func post()
}

extension CC_AccessibilityNotifications {
    public func post() {
        if let a = self as? CCAnnouncement {
            DispatchQueue.main.async { UIAccessibility.post(notification: .announcement, argument: a.text) }
        }
    }
}

public struct CCAnnouncement: CC_AccessibilityNotifications {
    public typealias _Info = NSAttributedString
    let text: NSAttributedString
    public init(_ announcement: AttributedString) { text = NSAttributedString(announcement) }
    public init(_ announcement: String) { text = NSAttributedString(string: announcement) }
    public init(_ announcement: NSAttributedString) { text = announcement }
}

// MARK: - SwiftUI Color.mix (iOS 18)

public struct CCGradientColorSpace: Hashable, Sendable {
    let k: Int
    public static let device = CCGradientColorSpace(k: 0)
    public static let perceptual = CCGradientColorSpace(k: 1)
}

extension Color {
    // The app passes a system SwiftUI.Gradient.ColorSpace here (it binds that type to SwiftUI): never read colorSpace.
    public func mix(with rhs: Color, by fraction: Double, in colorSpace: CCGradientColorSpace = .perceptual) -> Color {
        let t = CGFloat(min(max(fraction, 0), 1))
        let a = UIColor(self), b = UIColor(rhs)
        return Color(uiColor: UIColor { traits in
            var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
            var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
            a.resolvedColor(with: traits).getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            b.resolvedColor(with: traits).getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
            return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: a1 + (a2 - a1) * t)
        })
    }
}

// MARK: - RegexBuilder (Swift 5.9): _RegexFactory.ignoreCapturesInTypedOutput
// Builder blocks compiled with a 5.9+ toolchain wrap capture-less components with this. Exported under the
// target's mangled name (self is an empty struct, so a free function has the same explicit arguments).
@_silgen_name("$s17_StringProcessing13_RegexFactoryV27ignoreCapturesInTypedOutputyAA0C0VySsGxAA0C9ComponentRzlF")
public func cc_regex_ignoreCaptures<T: RegexComponent>(_ child: T) -> Regex<Substring> {
    let r = child.regex
    if let s = Regex<Substring>(Regex<AnyRegexOutput>(r)) { return s }   // no captures: same tree
    return unsafeBitCast(r, to: Regex<Substring>.self)                  // has captures: keep them (pre-5.9 behaviour)
}
