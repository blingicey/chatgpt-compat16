#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import MapKit

// Drive the graph defaults with the actual projected attributes. These are
// distinct from just applying the scrollTargetBehavior modifier on iOS 16.
private struct CoverInputs: View {
    let page = CCPagingScrollTargetBehavior()
    let align = CCViewAlignedScrollTargetBehavior(limitBehavior: .alwaysByOne)
    let effect = CCEmptyVisualEffect()
    let layout = HStackLayout()
    let text: Text
    var body: EmptyView { EmptyView() }
    nonisolated static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        var next = inputs
        CCPagingScrollTargetBehavior._makeInputs(view[\.page], inputs: &next)
        CCViewAlignedScrollTargetBehavior._makeInputs(view[\.align], inputs: &next)
        _ = HStackLayout.g16__makeLayoutView(root: view[\.layout], inputs: next) { _, _ in
            preconditionFailure("unexpected layout child request")
        }
        return CCEmptyVisualEffect._makeVisualEffect(effect: view[\.effect], inputs: next) { _, child in
            Text._makeView(view: view[\.text], inputs: child)
        }
    }
}

@MainActor @_cdecl("cc_selftest_covergraph")
public func cc_selftest_covergraph() {
    coverRun("covergraph", [
        CoverCase("inputs") { n, _ in CoverInputs(text: Text(verbatim: "\(n)")) },
        CoverCase("visual") { n, _ in
            Image(systemName: "star").visualEffect { (effect: CCEmptyVisualEffect, g: GeometryProxy) in
                effect.scaleEffect(x: 1, y: 0.95).offset(x: min(2, g.size.width), y: CGFloat(n)).opacity(0.9)
            }
        },
        CoverCase("scrollEffect") { n, _ in
            ScrollView(.horizontal) {
                Text(verbatim: "\(n)").scrollTransition(CCScrollTransitionConfiguration.interactive.threshold(.centered),
                                                        axis: .horizontal) { effect, phase in
                    effect.scaleEffect(CGFloat(1 - 0.2 * abs(phase.value))).opacity(0.75)
                }
            }
        },
        CoverCase("paging") { n, _ in
            ScrollView(.horizontal) {
                LazyHStack {
                    ForEach(0..<3, id: \.self) { i in Text(verbatim: "\(n + i)").frame(width: 160) }
                }.scrollTargetLayout()
            }.scrollTargetBehavior(CCPagingScrollTargetBehavior())
                .onScrollPhaseChange { (_: CCScrollPhase, _: CCScrollPhase, _: CCScrollPhaseChangeContext) in }
                .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) { _ in }
        },
        CoverCase("insets") { n, _ in
            ScrollView { Text("A") }
                .contentMargins(.vertical, EdgeInsets(top: CGFloat(n), leading: 0, bottom: 1, trailing: 0),
                                for: CCContentMarginPlacement.scrollContent)
                .scrollIndicatorsFlash(onAppear: n == 1)
        },
        CoverCase("anchor") { n, _ in
            ScrollView { LazyVStack { Text(verbatim: "\(n)") } }
                .defaultScrollAnchor(.bottom)
                .defaultScrollAnchor(.center, for: CCScrollAnchorRole.alignment)
        },
        CoverCase("geometry") { n, _ in
            Text(verbatim: "\(n)").onGeometryChange(for: CGSize.self, of: { $0.size }) { _, _ in }
        },
        CoverCase("relativeClosure") { n, _ in
            ScrollView(.horizontal) {
                Text(verbatim: "\(n)").containerRelativeFrame(.horizontal, alignment: .leading) { v, _ in v * 0.5 }
            }
        },
        CoverCase("relativeCount") { n, _ in
            ScrollView(.horizontal) {
                Text(verbatim: "\(n)").containerRelativeFrame(.horizontal, count: 3, span: 1, spacing: 4)
            }
        },
        CoverCase("transition") { n, _ in
            CCMoveTransition(edge: .leading).combined(with: CCOpacityTransition())
                .apply(content: Text(verbatim: "\(n)"), phase: .identity)
        }
    ])
}

// CGF b2d233c, Map<MapContentView<AnyHashable, TupleMapContent<
// (ForEach<[Route], String, ...>, ForEach<[Pin], AnyHashable, ...>, UserAnnotation<...>)>>>.
// The compatibility Map initializer drops the builder. Force both ForEach
// specializations before calling it and check their data separately.
private struct CoverRoute: Identifiable { let id: String }
private struct CoverPin: Identifiable { let id: AnyHashable }
private struct CoverMap: View {
    let n: Int
    let input: CoverInput
    var body: some View {
        let routes = ForEach([CoverRoute(id: "A")]) { _ in
            CCMKPolyline(MKPolyline(coordinates: [CLLocationCoordinate2D(latitude: 0, longitude: 0)], count: 1)).stroke(Color.blue, style: StrokeStyle(lineWidth: 2))
        }
        let pins = ForEach([CoverPin(id: AnyHashable(n))]) { pin in
            CCMKAnnotation("A", coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
                           anchor: .center) { Text("A").id(pin.id) }.tag(pin.id)
        }
        let _ = input.require(n, routes.data.count == 1 && pins.data[0].id == AnyHashable(n))
        let annotation = CCMKUserAnnotation(anchor: .center) { Circle() }
        let content = CCMKTuple(value: (routes, pins, annotation))
        return Map(position: Binding<CCMKCameraPosition>.constant(.automatic), bounds: nil,
                   interactionModes: [.pan, .zoom], selection: Binding<AnyHashable?>.constant(nil), scope: nil) {
            content
        }
        .mapStyle(CCMKStyle.standard(elevation: .automatic, emphasis: .automatic,
                                      pointsOfInterest: .excludingAll, showsTraffic: false))
        .onMapCameraChange(frequency: CCMKCameraUpdateFrequency.continuous) { _ in }
        .frame(width: 250, height: CGFloat(140+n))
    }
}

@MainActor @_cdecl("cc_selftest_covermap")
public func cc_selftest_covermap() {
    coverRun("covermap", [
        CoverCase("map") { n, p in CoverMap(n: n, input: p) }
    ])
}
#endif
