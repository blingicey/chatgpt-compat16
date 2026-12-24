import Charts

// Charts.swiftinterface 362-370, 1657, 1987. The client constructs the
// tuple in-place, so even an empty renderer must preserve the entire pack.
@available(iOS 17, *)
@frozen public struct CCChartTuple<each T> {
    public var elements: (repeat each T)
}

@available(iOS 17, *)
extension CCChartTuple: ChartContent where repeat each T: ChartContent {
    @MainActor @preconcurrency public var body: some ChartContent { return ChartContentBuilder.buildBlock() }
}

@available(iOS 17, *)
extension CCChartTuple: AxisContent where repeat each T: AxisContent {
    public static func _makeAxisContent(_ content: Self, _ inputs: _AxisContentInputs) -> _AxisContentOutputs {
        Optional<AxisMarks<AxisTick>>._makeAxisContent(nil, inputs)
    }
}

@available(iOS 17, *)
extension CCChartTuple: AxisMark where repeat each T: AxisMark {
    public static func _layoutAxisMark(_ content: Self, _ inputs: _AxisMarkLayoutInputs) {}
    public static func _renderAxisMark(_ content: Self, _ inputs: _AxisMarkRenderInputs) -> _AxisMarkRenderOutputs {
        Optional<AxisTick>._renderAxisMark(nil, inputs)
    }
}
