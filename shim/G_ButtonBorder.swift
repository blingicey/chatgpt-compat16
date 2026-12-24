import SwiftUI

// ButtonBorderShape already has a type descriptor on 16. The getter must
// return the real value in the caller's indirect buffer (CGF 0x8d38968).
@_silgen_name("$s7SwiftUI5ShapePA2A012ButtonBorderC0VRszrlE06buttonE0AEvgZ")
public func g16ButtonBorder() -> ButtonBorderShape { .automatic }

// Swift won't let us spell a second ButtonBorderShape:Shape conformance.
// Generate the method implementations on a single-field, layout-compatible
// adapter. Only the conformance descriptor in G_ButtonBorder.s is imported
// by the client. No alias of the SDK type, accessor or value witnesses.
public struct G16BorderRenderer: Shape {
    private let original: ButtonBorderShape
    // The module also declares Shape.layoutDirectionBehavior with our own CC type (Animation17.swift), so a
    // conforming type must spell the iOS 17 requirement itself (same as Tabs18.swift).
    @available(iOS 17.0, *) public nonisolated var layoutDirectionBehavior: SwiftUI.LayoutDirectionBehavior { .fixed }
    public nonisolated func path(in rect: CGRect) -> Path {
        RoundedRectangle(cornerRadius: min(8, max(0, min(rect.width, rect.height) / 2)),
                         style: .continuous).path(in: rect)
    }
}

@_cdecl("g16_border_renderer_metadata")
public func g16BorderRendererMetadata() -> UnsafeRawPointer? {
    guard MemoryLayout<G16BorderRenderer>.size == MemoryLayout<ButtonBorderShape>.size,
          MemoryLayout<G16BorderRenderer>.alignment == MemoryLayout<ButtonBorderShape>.alignment,
          MemoryLayout<G16BorderRenderer>.stride == MemoryLayout<ButtonBorderShape>.stride else { return nil }
    return unsafeBitCast(G16BorderRenderer.self as Any.Type, to: UnsafeRawPointer.self)
}
