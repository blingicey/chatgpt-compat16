import SwiftUI

// ButtonBorderShape already has a type descriptor on 16. The getter must
// return the real value in the caller's indirect buffer (CGF 0x8d38968).
@_silgen_name("$s7SwiftUI5ShapePA2A012ButtonBorderC0VRszrlE06buttonE0AEvgZ")
public func g16ButtonBorder() -> ButtonBorderShape { .automatic }

// The underlying iOS 16 value stays intact. The real SDK supplies Path's
// frozen layout and the continuous corner calculation. The compatibility
// conformance in GPTCompat16Conf only forwards the indirect result buffer.
@_silgen_name("g16_border_make_path")
public func g16BorderMakePath(_ rect: CGRect) -> SwiftUI.Path {
    RoundedRectangle(cornerRadius: min(8, max(0, min(rect.width, rect.height) / 2)),
                     style: .continuous).path(in: rect)
}
