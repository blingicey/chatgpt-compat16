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

#if targetEnvironment(simulator) && CC_BORDER_TEST
import CoreGraphics

@_silgen_name("cc_border_make_path")
private func ccBorderMakePath(_ rect: CGRect) -> SwiftUI.Path

// A dynamic Shape cast alone does not provide the metadata and private
// associated-type cache required by SwiftUI's generic animation machinery.
// Ask the compiler to emit a genuine conformance for the original SDK type.
extension ButtonBorderShape: Shape {
    public typealias Body = _ShapeView<ButtonBorderShape, ForegroundStyle>
    public nonisolated var animatableData: EmptyAnimatableData {
        get { EmptyAnimatableData() }
        set {}
    }
    public nonisolated func path(in rect: CGRect) -> SwiftUI.Path {
        ccBorderMakePath(rect)
    }
}
#endif
