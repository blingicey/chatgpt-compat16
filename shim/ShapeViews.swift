// iOS 17 SwiftUI.StrokeShapeView / StrokeBorderShapeView (aliased to CC*). In the iOS 17 SDK,
// Shape.stroke(...) / strokeBorder(...) are inlinable and build these frozen structs field by field inside
// the app, so the stored properties must match Apple's order: shape, style, strokeStyle, isAntialiased,
// background. Rendering uses the iOS 16 stroke APIs.
import SwiftUI

@frozen public struct CCStrokeShapeView<Content: Shape, Style: ShapeStyle, Background: View>: View {
    public var shape: Content
    public var style: Style
    public var strokeStyle: StrokeStyle
    public var isAntialiased: Bool
    public var background: Background

    public init(shape: Content, style: Style, strokeStyle: StrokeStyle, isAntialiased: Bool, background: Background) {
        self.shape = shape; self.style = style; self.strokeStyle = strokeStyle
        self.isAntialiased = isAntialiased; self.background = background
    }

    public var body: some View {
        ZStack {
            background
            shape.stroke(style, style: strokeStyle)
        }
    }
}

@frozen public struct CCStrokeBorderShapeView<Content: InsettableShape, Style: ShapeStyle, Background: View>: View {
    public var shape: Content
    public var style: Style
    public var strokeStyle: StrokeStyle
    public var isAntialiased: Bool
    public var background: Background

    public init(shape: Content, style: Style, strokeStyle: StrokeStyle, isAntialiased: Bool, background: Background) {
        self.shape = shape; self.style = style; self.strokeStyle = strokeStyle
        self.isAntialiased = isAntialiased; self.background = background
    }

    public var body: some View {
        ZStack {
            background
            shape.strokeBorder(style, style: strokeStyle, antialiased: isAntialiased)
        }
    }
}
