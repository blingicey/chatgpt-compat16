// Conformances iOS 17 added to existing iOS 16 types. Compiled against shim/fake/SwiftUI.swiftinterface
// (the real SDK already declares them, so the compiler would refuse them there). Module GPTCompat16Conf;
// tools/aliases.py maps "... in GPTCompat16Conf" onto the "... in SwiftUI" symbols the app imports.
import SwiftUI
import CoreFoundation

extension KeyEquivalent: Hashable {
    public static func == (a: KeyEquivalent, b: KeyEquivalent) -> Bool { a.character == b.character }
    public func hash(into hasher: inout Hasher) { hasher.combine(character) }
}

extension Double: Animatable {}
extension CGFloat: Animatable {}
