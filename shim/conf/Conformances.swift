// Conformances iOS 17 added to existing iOS 16 types. Compiled against shim/fake/SwiftUI.swiftinterface
// (the real SDK already declares them, so the compiler would refuse them there). Module GPTCompat16Conf;
// tools/aliases.py maps "... in GPTCompat16Conf" onto the "... in SwiftUI" symbols the app imports.
import SwiftUI
import CoreFoundation
import CoreGraphics

extension KeyEquivalent: Hashable {
    public static func == (a: KeyEquivalent, b: KeyEquivalent) -> Bool { a.character == b.character }
    public func hash(into hasher: inout Hasher) { hasher.combine(character) }
}

extension Double: Animatable {}
extension CGFloat: Animatable {}

@_silgen_name("g16_border_make_path")
private func g16BorderMakePath(_ rect: CGRect) -> SwiftUI.Path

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
        g16BorderMakePath(rect)
    }
}

#if targetEnvironment(simulator)
// Compare the actual minimal module's width/height proposal with the SDK
// value in T_ABI. The native template is never linked into a device build.
@_silgen_name("cc_border_proposal_layout")
public func ccBorderProposalLayout() -> [Int] {
    [MemoryLayout<ProposedViewSize>.size, MemoryLayout<ProposedViewSize>.stride,
     MemoryLayout<ProposedViewSize>.alignment]
}
#endif
