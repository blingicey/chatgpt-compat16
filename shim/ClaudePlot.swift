import Charts
import SwiftUI

// MAIN's lowered chart records keep their ordinary (2...8 element) tuples.
// Erase each ChartContent independently so the 16.x renderer never needs
// to instantiate the variadic BuilderTuple or parse the original pack.
@frozen public struct CCPlot<Elements> {
    public var elements: Elements

    fileprivate var children: [Any] {
        let m = Mirror(reflecting: elements)
        guard m.displayStyle == .tuple else { return [elements] }
        return m.children.map(\.value)
    }

    @MainActor fileprivate var marks: [AnyChartContent] {
        children.compactMap { item in
            guard let item = item as? any ChartContent else { return nil }
            return AnyChartContent(erasing: item)
        }
    }
}

extension CCPlot: ChartContent {
    @MainActor @preconcurrency public var body: some ChartContent {
        let values = marks
        return ForEach(values.indices, id: \.self) { i in values[i] }
    }
}

// Axis renderer outputs have no public append operation on 16. Use a
// real axis / tick when available, with matching layout and render inputs.
extension CCPlot: AxisContent {
    public static func _makeAxisContent(_ content: Self, _ inputs: _AxisContentInputs) -> _AxisContentOutputs {
        func render<A: AxisContent>(_ a: A) -> _AxisContentOutputs { A._makeAxisContent(a, inputs) }
        for child in content.children {
            if let a = child as? any AxisContent { return render(a) }
        }
        return Optional<AxisMarks<AxisTick>>._makeAxisContent(nil, inputs)
    }
}

extension CCPlot: AxisMark {
    public static func _layoutAxisMark(_ content: Self, _ inputs: _AxisMarkLayoutInputs) {
        func layout<A: AxisMark>(_ a: A) { A._layoutAxisMark(a, inputs) }
        for child in content.children {
            if let a = child as? any AxisMark { layout(a); return }
        }
    }
    public static func _renderAxisMark(_ content: Self, _ inputs: _AxisMarkRenderInputs) -> _AxisMarkRenderOutputs {
        func render<A: AxisMark>(_ a: A) -> _AxisMarkRenderOutputs { A._renderAxisMark(a, inputs) }
        for child in content.children {
            if let a = child as? any AxisMark { return render(a) }
        }
        return Optional<AxisTick>._renderAxisMark(nil, inputs)
    }
}

#if targetEnvironment(simulator)
import UIKit
@MainActor func ccPlotTest(_ log: CCRoundLog) {
    let red = CCColorResolved(red: 0.91, green: 0.04, blue: 0.06)
    let plot = CCPlot(elements: (
        BarMark(x:.value("X","a"), y:.value("Y",3)).foregroundStyle(red),
        BarMark(x:.value("X","b"), y:.value("Y",7)).foregroundStyle(red)))
    let chart = Chart { plot }.frame(width:280,height:160)
    let image = ImageRenderer(content: chart).cgImage
    var count = 0
    if let image, let c = CGContext(data:nil,width:280,height:160,bitsPerComponent:8,
        bytesPerRow:1120,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) {
        c.draw(image,in:CGRect(x:0,y:0,width:280,height:160))
        if let p = c.data?.assumingMemoryBound(to:UInt8.self) {
            for i in stride(from:0,to:280*160*4,by:4) where p[i]>175 && p[i+1]<80 && p[i+2]<80 { count += 1 }
        }
    }
    log.check(plot.marks.count == 2 && count>200,"chart.bar","two marks, drawn pixels","marks=\(plot.marks.count) pixels=\(count)")
}
#endif
