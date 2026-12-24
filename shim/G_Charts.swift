import Charts
import Foundation
import SwiftUI

public struct CCChartOverflow {
    public struct Boundary {
        public static var chart: Self { Self() }
    }
    public struct Strategy {
        public static var disabled: Self { Self() }
        public static func fit(to boundary: Boundary) -> Self { Self() }
    }
    public init(x: Strategy, y: Strategy) {}
}

extension ChartProxy {
    public var g16_plotFrame: Anchor<CGRect>? { plotAreaFrame }
    public var g16_plotSize: CGSize { plotAreaSize }
    public func g16_angle(at point: CGPoint) -> Angle {
        let x = point.x - plotAreaSize.width * 0.5
        let y = point.y - plotAreaSize.height * 0.5
        let a = atan2(Double(x), -Double(y))
        return .radians(a < 0 ? a + 2 * .pi : a)
    }
    public func g16_value<P: Plottable>(atAngle angle: Angle, as type: P.Type) -> P? { nil }
}
extension ChartContent {
    nonisolated public func annotation<C: View>(position: AnnotationPosition, alignment: Alignment,
        spacing: CGFloat?, overflowResolution: CCChartOverflow, @ViewBuilder content: () -> C)
        -> some ChartContent {
        annotation(position: position, alignment: alignment, spacing: spacing, content: content)
    }
    nonisolated public func g16_zIndex(_ value: Double) -> some ChartContent { self }
}

// Use the system's empty primitive rather than inventing renderer outputs.
@MainActor @preconcurrency public struct CCChartSector: ChartContent {
    nonisolated public init<P: Plottable>(angle: PlottableValue<P>, innerRadius: MarkDimension,
                                         outerRadius: MarkDimension, angularInset: CGFloat?) {}
    public var body: some ChartContent { return ChartContentBuilder.buildBlock() }
}
