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

// The 16.x builders still expose their fixed-arity BuilderPair operations.
// Fold the erased elements in source order, then let Charts lay out and
// render the resulting tree. Both mark phases must see the same structure.
extension CCPlot: AxisContent {
    public static func _makeAxisContent(_ content: Self, _ inputs: _AxisContentInputs) -> _AxisContentOutputs {
        var axis: AnyAxisContent?
        for child in content.children {
            guard let item = child as? any AxisContent else { continue }
            let next = AnyAxisContent(item)
            if let first = axis {
                axis = AnyAxisContent(AxisContentBuilder.buildPartialBlock(accumulated: first, next: next))
            } else {
                axis = next
            }
        }
        return Optional<AnyAxisContent>._makeAxisContent(axis, inputs)
    }
}

extension CCPlot: AxisMark {
    private var axisMarks: AnyAxisMark? {
        var marks: AnyAxisMark?
        for child in children {
            guard let item = child as? any AxisMark else { continue }
            let next = AnyAxisMark(item)
            if let first = marks {
                marks = AnyAxisMark(AxisMarkBuilder.buildPartialBlock(accumulated: first, next: next))
            } else {
                marks = next
            }
        }
        return marks
    }

    public static func _layoutAxisMark(_ content: Self, _ inputs: _AxisMarkLayoutInputs) {
        Optional<AnyAxisMark>._layoutAxisMark(content.axisMarks, inputs)
    }
    public static func _renderAxisMark(_ content: Self, _ inputs: _AxisMarkRenderInputs) -> _AxisMarkRenderOutputs {
        Optional<AnyAxisMark>._renderAxisMark(content.axisMarks, inputs)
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

    // Four disjoint colors make a missing child observable even if Charts
    // still renders both bars or substitutes its default axes. As in MAIN,
    // X has two AxisMarks groups and Y pairs a conditional with a label.
    let xLabels = AxisMarks(position: .bottom, values: ["a", "b"]) { value in
        AxisValueLabel {
            Text(value.as(String.self) == "a" ? "ONE" : "TWO")
                .font(.headline).foregroundColor(Color(red: 1, green: 0, blue: 1))
        }
    }
    let xTicks = AxisMarks(position: .bottom, values: ["a", "b"]) {
        AxisTick(length: 12, stroke: StrokeStyle(lineWidth: 4))
            .foregroundStyle(Color(red: 0, green: 0, blue: 1))
    }
    @AxisMarkBuilder func yTick(_ first: Bool) -> some AxisMark {
        if first {
            AxisTick(length: 12, stroke: StrokeStyle(lineWidth: 4))
                .foregroundStyle(Color(red: 0, green: 1, blue: 1))
        } else {
            AxisTick(length: 8, stroke: StrokeStyle(lineWidth: 4))
                .foregroundStyle(Color(red: 0, green: 1, blue: 1))
        }
    }
    let axes = Chart { plot }
        .chartXAxis { CCPlot(elements: (xLabels, xTicks)) }
        .chartYAxis {
            AxisMarks(position: .leading, values: [2, 5]) { value in
                CCPlot(elements: (yTick(value.index == 0), AxisValueLabel {
                    Text(value.index == 0 ? "LOW" : "HIGH")
                        .font(.headline).foregroundColor(Color(red: 0, green: 1, blue: 0))
                }))
            }
        }
        .frame(width: 300, height: 180)
        .padding()
        .background(Color.white)
    guard let window = log.host(axes) else { return }
    window.windowLevel = UIWindow.Level(rawValue: 0.25)
    log.afterInitialLayout(in: window) {
        defer { log.done() }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        var drawn = false
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            drawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard drawn, !window.isHidden, let cg = image.cgImage,
              let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8,
                  bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let p = ctx.data?.assumingMemoryBound(to: UInt8.self) else {
            log.check(false, "chart.axes", "visible window", "snapshot failed")
            return
        }
        ctx.draw(cg, in: window.bounds)
        var xLabel = 0, xTick = 0, yLabel = 0, yTick = 0
        for i in stride(from: 0, to: cg.width * cg.height * 4, by: 4) {
            let (r, g, b) = (p[i], p[i+1], p[i+2])
            if r > 170 && g < 90 && b > 170 { xLabel += 1 }
            if r < 90 && g < 90 && b > 170 { xTick += 1 }
            if r < 90 && g > 170 && b < 90 { yLabel += 1 }
            if r < 90 && g > 170 && b > 170 { yTick += 1 }
        }
        log.check(xLabel > 15 && xTick > 8, "chart.x", "both X groups on screen",
                  "label=\(xLabel) tick=\(xTick)")
        log.check(yLabel > 15 && yTick > 8, "chart.y", "both Y marks on screen",
                  "label=\(yLabel) tick=\(yTick)")
    }
}
#endif
