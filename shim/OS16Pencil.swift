import PencilKit
import UIKit

// Keep the native EraserType and PKTool witness. On early 16.x PencilKit
// supports its own bitmap width only. The range is for the caller's slider.
extension PKEraserTool.EraserType {
    public var g16_validWidthRange: ClosedRange<CGFloat> { 1...100 }
}

extension PKEraserTool {
    public init(_ type: EraserType, g16_width width: CGFloat) {
        self.init(type)
    }
}
