import SwiftUI
import UIKit
import Charts

// SwiftUICore.swiftinterface 15679–15741. Keep the actual iOS 16 _ShapeView
// (shape, style, fillStyle). Only its iOS 17 conformance is new.
public protocol CCShapeView<Content>: View {
    associatedtype Content: Shape
    var shape: Content { get }
}

extension _ShapeView: CCShapeView {}
extension CCStrokeShapeView: CCShapeView {
    public var shape: Content { view.content.shape.shape }
}
extension CCStrokeBorderShapeView: CCShapeView {}

extension Shape {
    // iOS 16's Shape has no such witness slot. Use the same default as
    // Animation17.swift without ever dispatching into a shorter table.
    @_silgen_name("$s7SwiftUI5ShapeP23layoutDirectionBehaviorAA06LayouteF0OvgTj")
    nonisolated public func ccShapeDirection() -> CCLayoutDirectionBehavior { .fixed }
}

extension Path {
    public func normalized(eoFill: Bool) -> Path {
        Path(cgPath.normalized(using: eoFill ? .evenOdd : .winding))
    }

    public func subtracting(_ other: Path, eoFill: Bool) -> Path {
        Path(cgPath.subtracting(other.cgPath, using: eoFill ? .evenOdd : .winding))
    }
}

// The axis labels at indexed 128ed and 128f2 instantiate
// _ForegroundStyleModifier<Color.Resolved>, including via 128a8.
// Metadata lookup itself requires the style witness on the replacement.
extension CCColorResolved: ShapeStyle {
    public func _apply(to shape: inout _ShapeStyle_Shape) {
        Color(self)._apply(to: &shape)
    }

    // This type is frozen. Keep the four linear Float channels defined in
    // Animation17.swift and convert display P3 into the same working space.
    public init(colorSpace: Color.RGBColorSpace, red: Float, green: Float, blue: Float, opacity: Float) {
        switch colorSpace {
        case .sRGBLinear:
            self.init(linear: red, green, blue, opacity)
        case .displayP3:
            let source = UIColor(displayP3Red: CGFloat(red), green: CGFloat(green),
                                 blue: CGFloat(blue), alpha: CGFloat(opacity)).cgColor
            if let dst = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
               let components = source.converted(to: dst, intent: .defaultIntent, options: nil)?.components,
               components.count >= 3 {
                self.init(linear: Float(components[0]), Float(components[1]), Float(components[2]), opacity)
            } else {
                self.init(red: red, green: green, blue: blue, opacity: opacity)
            }
        default:
            self.init(red: red, green: green, blue: blue, opacity: opacity)
        }
    }
}

// The caller constructs Locations and Colors using the imported enum case
// tags. Preserve both payload alternatives in SDK order.
public struct CCMeshGradient: ShapeStyle {
    @frozen public struct BezierPoint {
        public var position, leadingControlPoint, topControlPoint: SIMD2<Float>
        public var trailingControlPoint, bottomControlPoint: SIMD2<Float>
    }
    public enum Locations {
        case points([SIMD2<Float>])
        case bezierPoints([BezierPoint])
    }
    public enum Colors {
        case colors([Color])
        case resolvedColors([CCColorResolved])
    }

    let stops: [Color]

    // As for Color.mix, callers pass SwiftUI.Gradient.ColorSpace. Both
    // arguments are resilient and indirectly passed. Never read the value.
    public init(width: Int, height: Int, locations: Locations, colors: Colors,
                background: Color, smoothsColors: Bool, colorSpace: CCGradientColorSpace) {
        let palette: [Color]
        switch colors {
        case .colors(let c): palette = c
        case .resolvedColors(let c): palette = c.map { Color($0) }
        }
        stops = palette.isEmpty ? [background] : palette
    }

    public func _apply(to shape: inout _ShapeStyle_Shape) {
        if stops.count == 1 {
            stops[0]._apply(to: &shape)
        } else {
            LinearGradient(colors: stops, startPoint: .topLeading, endPoint: .bottomTrailing)
                ._apply(to: &shape)
        }
    }
}

extension CCShader {
    public struct UsageType: Hashable, Sendable {
        public static let colorEffect = Self()
    }
    // Tabs18.swift renders the unshaded source. There is nothing to prewarm.
    public func compile(as type: UsageType) async throws {}
}

extension CCReplaceSymbolEffect {
    public struct MagicReplace: CCSymbolEffect, CCContentTransitionSymbolEffect {
        let fallback: CCReplaceSymbolEffect
        public var configuration: CCSymbolEffectConfiguration { fallback.configuration }
    }
    public func magic(fallback: Self) -> MagicReplace { MagicReplace(fallback: fallback) }
    public static var downUp: Self { .init() }
    public static var upUp: Self { .init() }
    public static var offUp: Self { .init() }
    public var wholeSymbol: Self { self }
}

extension CCChartOverflow.Boundary {
    public static var plot: Self { .chart }
}

extension View {
    public func chartGesture<G: Gesture>(_ gesture: @escaping (ChartProxy) -> G) -> some View {
        chartOverlay { proxy in
            Color.clear.contentShape(Rectangle()).simultaneousGesture(gesture(proxy))
        }
    }
}
