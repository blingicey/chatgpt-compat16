// iOS 17 SwiftUI.StrokeShapeView / StrokeBorderShapeView (aliased to CC*). They are @frozen and the app
// builds them with inlined (@_alwaysEmitIntoClient) initializers, so the stored layout must match the SDK
// exactly (SwiftUICore.swiftinterface): StrokeShapeView = { view }, StrokeBorderShapeView = { shape, view },
// view = ModifiedContent<_ShapeView<_StrokedShape<...>, Style>, _BackgroundModifier<Background>>.
// Those inner types exist on iOS 16 with the same layout, so rendering is just `view`.
import SwiftUI

@frozen public struct CCStrokeShapeView<Content: Shape, Style: ShapeStyle, Background: View>: View {
    public typealias ViewType = ModifiedContent<_ShapeView<_StrokedShape<Content>, Style>, _BackgroundModifier<Background>>
    public var view: ViewType

    public init(shape: Content, style: Style, strokeStyle: StrokeStyle, isAntialiased: Bool, background: Background) {
        view = ModifiedContent(
            content: _ShapeView(shape: _StrokedShape(shape: shape, style: strokeStyle),
                                style: style, fillStyle: FillStyle(antialiased: isAntialiased)),
            modifier: _BackgroundModifier(background: background, alignment: .center))
    }

    public var body: some View { view }
}

@frozen public struct CCStrokeBorderShapeView<Content: InsettableShape, Style: ShapeStyle, Background: View>: View {
    public typealias ViewType = ModifiedContent<_ShapeView<_StrokedShape<Content.InsetShape>, Style>, _BackgroundModifier<Background>>
    public var shape: Content
    public var view: ViewType

    public init(shape: Content, style: Style, strokeStyle: StrokeStyle, isAntialiased: Bool, background: Background) {
        self.shape = shape
        view = ModifiedContent(
            content: _ShapeView(shape: _StrokedShape(shape: shape.inset(by: strokeStyle.lineWidth * 0.5), style: strokeStyle),
                                style: style, fillStyle: FillStyle(antialiased: isAntialiased)),
            modifier: _BackgroundModifier(background: background, alignment: .center))
    }

    public var body: some View { view }
}
