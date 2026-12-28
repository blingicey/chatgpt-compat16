#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Read the layout protocol itself, in addition to the final window rect.
// Never publish these samples back into SwiftUI.
private final class CCMetricSample {
    var sizes: [CGSize] = []
    var guides: [CGFloat] = []
    var spacing: [CGFloat] = []
}
private struct CCMetricLayout: Layout {
    let sample: CCMetricSample
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        return subviews[0].sizeThatFits(proposal)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let a = subviews[0], b = subviews[1]
        let offers: [ProposedViewSize] = [
            .unspecified, .init(width: 0, height: nil), .init(width: nil, height: 0),
            .init(width: 600, height: nil), .init(width: nil, height: 600), proposal
        ]
        sample.sizes = offers.map { a.sizeThatFits($0) }
        let d = a.dimensions(in: proposal)
        sample.guides = [d[HorizontalAlignment.leading], d[HorizontalAlignment.trailing],
                         d[VerticalAlignment.top], d[VerticalAlignment.firstTextBaseline],
                         d[VerticalAlignment.lastTextBaseline]]
        sample.spacing = [a.spacing.distance(to: b.spacing, along: .horizontal),
                          b.spacing.distance(to: a.spacing, along: .horizontal),
                          a.spacing.distance(to: b.spacing, along: .vertical),
                          b.spacing.distance(to: a.spacing, along: .vertical)]
        a.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
        b.place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
    }
}

private struct CCMetricScreen: View {
    let measures: [CCMetricSample]
    private func label(_ key: Int) -> some View {
        Text("Ag").font(.body)
            .alignmentGuide(.leading) { d in d.width / 3 }
            .alignmentGuide(.top) { d in d.height / 4 }
            .background(CCWindowMark(key))
    }
    private func read<Child: View>(_ k: Int, @ViewBuilder child: () -> Child) -> some View {
        CCMetricLayout(sample: measures[k]) {
            child()
            Text("A").hidden()
        }
    }
    private func lane(_ i: Int) -> some View {
        VStack(spacing: 4) {
            ScrollView(.horizontal) {
                read(i) {
                    if i == 0 { label(i).containerRelativeFrame(.horizontal, alignment: .leading) }
                    else { label(i).frame(width: 210, alignment: .leading) }
                }
            }.frame(width: 210, height: 44)
            read(i+1) {
                let strip = ScrollView(.horizontal) { label(i+1) }
                    .fixedSize(horizontal: false, vertical: true)
                if i == 0 { strip.scrollClipDisabled() }
                else { strip }
            }.frame(width: 210, height: 44)
            read(i+2) {
                if i == 0 {
                    Group(subviews: label(i+2)) { children in
                        if let value = children.first { value }
                    }
                } else { label(i+2) }
            }.frame(width: 210, height: 44)
            read(i+3) {
                if i == 0 {
                    CCContentUnavailableView(label: { label(i+3) }, description: { EmptyView() }, actions: { EmptyView() })
                } else {
                    VStack(spacing: 12) { label(i+3) }
                        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.frame(width: 210, height: 86)
        }
    }
    var body: some View {
        VStack(spacing: 12) { lane(0); lane(4) }
    }
}

@MainActor @_cdecl("cc_selftest_layoutmetrics")
public func cc_selftest_layoutmetrics() {
    let log = CCRoundLog("layoutmetrics", afterHost: true, timeout: 25)
    let m = (0..<8).map { _ in CCMetricSample() }
    _ = log.host(CCMetricScreen(measures: m), staged: true) { w in
        log.afterInitialLayout(in: w) {
            let b = CCWindowBox.all(w)
            @MainActor func check(_ label: String, _ a: [CGFloat], _ ref: [CGFloat]) {
                let equal = !ref.isEmpty && a.count == ref.count && zip(a, ref).allSatisfy { abs($0.0 - $0.1) < 0.51 }
                log.check(equal, label, "\(ref)", "\(a)")
            }
            for i in 0..<4 {
                let a = m[i], ref = m[i+4]
                ccCompareWindow(log, "window.\(i)", b[i]?.rect, b[i+4]?.rect, dy: -242)
                check("width.\(i)", a.sizes.map(\.width), ref.sizes.map(\.width))
                check("height.\(i)", a.sizes.map(\.height), ref.sizes.map(\.height))
                check("guides.\(i)", a.guides, ref.guides)
                check("spacing.\(i)", a.spacing, ref.spacing)
            }
            log.done()
        }
    }
}
#endif
