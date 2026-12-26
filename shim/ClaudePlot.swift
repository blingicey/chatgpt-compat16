import Charts

// The 1.261223.19 chart builder stores a single Swift tuple in place.
// Use that entire tuple as one ordinary type argument. The iOS 16 runtime
// can construct its metadata and look up unconditional witnesses without
// having to parse a pack or a conditional conformance on each element.
// The original pack-based exports remain available to other profiles.
@frozen public struct CCPlot<Elements> {
    public var elements: Elements
}

extension CCPlot: ChartContent {
    @MainActor @preconcurrency public var body: some ChartContent {
        ChartContentBuilder.buildBlock()
    }
}

extension CCPlot: AxisContent {
    public static func _makeAxisContent(_ content: Self, _ inputs: _AxisContentInputs) -> _AxisContentOutputs {
        Optional<AxisMarks<AxisTick>>._makeAxisContent(nil, inputs)
    }
}

extension CCPlot: AxisMark {
    public static func _layoutAxisMark(_ content: Self, _ inputs: _AxisMarkLayoutInputs) {}
    public static func _renderAxisMark(_ content: Self, _ inputs: _AxisMarkRenderInputs) -> _AxisMarkRenderOutputs {
        Optional<AxisTick>._renderAxisMark(nil, inputs)
    }
}
