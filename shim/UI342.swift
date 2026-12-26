import SwiftUI
import WidgetKit

// iOS 16 can only apply a hint unconditionally. Preserve the content and
// its existing accessibility attachment when a conditional hint is off.
extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    @_disfavoredOverload
    public func accessibilityHint<S: StringProtocol>(_ hint: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityHint(Text(hint)) : self
    }
}

public struct CCSectionCollection: RandomAccessCollection {
    let items: [CCSectionConfiguration]
    public var startIndex: Int { items.startIndex }
    public var endIndex: Int { items.endIndex }
    public subscript(index: Int) -> CCSectionConfiguration { items[index] }
}

public struct CCGroupSectionsOfContent<Sections: View, Content: View>: View {
    let sections: Sections
    let transform: (CCSectionCollection) -> Content
    public var body: some View {
        transform(CCSectionCollection(items: ccStaticSections(sections)))
    }
}

extension Group {
    public init<Base: View, Result: View>(sections view: Base,
            @ViewBuilder transform: @escaping (CCSectionCollection) -> Result)
        where Content == CCGroupSectionsOfContent<Base, Result> {
        self.init { CCGroupSectionsOfContent(sections: view, transform: transform) }
    }
}

private struct CCAnchoredSize<S: Shape>: Shape {
    let shape: S
    let width: CGFloat
    let height: CGFloat
    let anchor: UnitPoint
    func path(in rect: CGRect) -> Path {
        let x = rect.minX + (rect.width - width) * anchor.x
        let y = rect.minY + (rect.height - height) * anchor.y
        return shape.path(in: CGRect(x: x, y: y, width: width, height: height))
    }
}

extension Shape {
    public func size(width: CGFloat, height: CGFloat, anchor: UnitPoint) -> some Shape {
        CCAnchoredSize(shape: self, width: width, height: height, anchor: anchor)
    }
}

extension CCUnitCurve {
    public func velocity(at progress: Double) -> Double {
        guard (0...1).contains(progress) else { return 0 }
        if p1x == p1y && p2x == p2y { return 1 }
        var lo = 0.0, hi = 1.0
        for _ in 0..<48 {
            let t = (lo + hi) / 2, u = 1 - t
            let x = 3 * u * u * t * p1x + 3 * u * t * t * p2x + t * t * t
            if x < progress { lo = t } else { hi = t }
        }
        let t = progress == 0 || progress == 1 ? progress : (lo + hi) / 2
        let u = 1 - t
        func derivative(_ a: Double, _ b: Double) -> Double {
            u * u * a + 2 * u * t * (b - a) + t * t * (1 - b)
        }
        // A repeated endpoint has zero first derivative on both axes.
        // The next distinct control point determines its one-sided slope.
        if t == 0 && p1x == 0 && p1y == 0 { return p2y / p2x }
        if t == 1 && p2x == 1 && p2y == 1 { return (1 - p1y) / (1 - p1x) }
        return derivative(p1y, p2y) / derivative(p1x, p2x)
    }
}

// iOS 16 draws Text itself. No custom glyph runs or text layout
// preferences are emitted, but their generic types must resolve.
public struct CCTextLayoutKey: PreferenceKey {
    public struct AnchoredLayout: Equatable {
        public var origin: Anchor<CGPoint>
        public var layout: CCTextLayout
    }
    public static let defaultValue: [AnchoredLayout] = []
    public static func reduce(value: inout [AnchoredLayout], nextValue: () -> [AnchoredLayout]) {
        value.append(contentsOf: nextValue())
    }
}

extension CCTextLayout {
    public struct RunSlice: RandomAccessCollection, Equatable {
        public var run: Run
        public var indices: Range<Int>
        public init(run: Run, indices: Range<Int>) { self.run = run; self.indices = indices }
        public var startIndex: Int { indices.lowerBound }
        public var endIndex: Int { indices.upperBound }
        public subscript(index: Int) -> RunSlice { self[index ..< index + 1] }
        public subscript(bounds: Range<Int>) -> RunSlice { RunSlice(run: run, indices: bounds) }
    }
}

extension GraphicsContext {
    public func draw(_ slice: CCTextLayout.RunSlice, options: CCTextLayout.DrawingOptions = .init()) {
        draw(slice.run, options: options)
    }
}

// The app imports the async dispatch record. The receiver is the real
// WidgetCenter. Bridge its iOS 14 callback and propagate the original error.
extension WidgetCenter {
    @_silgen_name("$s9WidgetKit0A6CenterC21currentConfigurationsSayAA0A4InfoVGyYaKFTj")
    public func ccCurrentConfigurations() async throws -> [WidgetInfo] {
        try await ccConfigurations { self.getCurrentConfigurations($0) }
    }
}

func ccConfigurations(_ start: (@escaping @Sendable (Result<[WidgetInfo], Error>) -> Void) -> Void)
    async throws -> [WidgetInfo] {
    try await withCheckedThrowingContinuation { continuation in
        start { continuation.resume(with: $0) }
    }
}

// There are no Control Center controls on iOS 16.
public struct CCControlInfo {}
