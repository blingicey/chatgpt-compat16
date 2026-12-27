#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import MapKit

// Drive the graph defaults with the actual projected attributes. These are
// distinct from just applying the scrollTargetBehavior modifier on iOS 16.
private struct CoverProjected: UIViewRepresentable {
    let n: Int
    let input: CoverInput
    func makeCoordinator() -> CoverInput { input }
    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        input.child = label
        input.childCreates += 1
        return label
    }
    func updateUIView(_ label: UILabel, context: Context) {
        label.tag = n + 1
        input.require(n, label.tag == n + 1)
    }
    static func dismantleUIView(_ label: UILabel, coordinator: CoverInput) {
        coordinator.childRemoves += 1
    }
}

// A zero-body primitive has no default list children. Keep the projection
// in the single-view graph, with a typed hosting root, just as spacegraph
// does. Each root must actually deliver the projected label to the window.
private struct CoverSingleRoot<V: View>: UIViewControllerRepresentable {
    let root: V
    func makeUIViewController(context: Context) -> UIHostingController<V> {
        UIHostingController(rootView: root)
    }
    func updateUIViewController(_ host: UIHostingController<V>, context: Context) {
        host.rootView = root
    }
}

private struct CoverNativeInputs: View {
    let modifier = EmptyModifier()
    let child: CoverProjected
    var body: EmptyView { EmptyView() }
    nonisolated static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        EmptyModifier._makeView(modifier: view[\.modifier], inputs: inputs) { _, next in
            CoverProjected._makeView(view: view[\.child], inputs: next)
        }
    }
}
private struct CoverInputs: View {
    let page = CCPagingScrollTargetBehavior()
    let align = CCViewAlignedScrollTargetBehavior(limitBehavior: .alwaysByOne)
    let effect = CCEmptyVisualEffect()
    let layout = HStackLayout()
    let child: CoverProjected
    var body: EmptyView { EmptyView() }
    nonisolated static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
        var next = inputs
        CCPagingScrollTargetBehavior._makeInputs(view[\.page], inputs: &next)
        CCViewAlignedScrollTargetBehavior._makeInputs(view[\.align], inputs: &next)
        _ = HStackLayout.g16__makeLayoutView(root: view[\.layout], inputs: next) { _, _ in
            preconditionFailure("unexpected layout child request")
        }
        return CCEmptyVisualEffect._makeVisualEffect(effect: view[\.effect], inputs: next) { _, childInputs in
            CoverProjected._makeView(view: view[\.child], inputs: childInputs)
        }
    }
}

// CGF abf5b72 and b3995f4 both pass _ViewModifier_Content<Self>.
private struct CoverWheel: ViewModifier {
    func body(content: Content) -> some View {
        content.scrollTransition(CCScrollTransitionConfiguration.interactive.threshold(.centered),
                                 axis: .horizontal) { effect, phase in
            let factor = CGFloat(1 - 0.2 * abs(phase.value))
            return effect.scaleEffect(x: factor, y: factor)
        }
    }
}

private struct CoverPush: ViewModifier {
    let n: Int
    func body(content: Content) -> some View {
        CCPushTransition(edge: .leading).apply(content: content, phase: n == 1 ? .willAppear : .identity)
            .blur(radius: n == 1 ? 1 : 0)
    }
}

// A system-only control with a change of AnyView's concrete type after the
// first layout. Keep this separate from the always-transformed control.
private struct CoverSwitch: ViewModifier {
    @State private var ready = false
    let n: Int
    func body(content: Content) -> some View {
        let base = AnyView(content)
        return (ready ? AnyView(base.scaleEffect(0.95).offset(x: 2, y: CGFloat(n))) : base)
            .background(GeometryReader { _ in Color.clear.onAppear { ready = true } })
    }
}
private struct CoverVisualLeaf: View {
    let n: Int
    let input: CoverInput
    var body: some View {
        Text(verbatim: "\(n)").background(CoverProjected(n: n, input: input))
    }
}

@MainActor @_cdecl("cc_selftest_covergraph")
public func cc_selftest_covergraph() {
    coverRun("covergraph", [
        CoverCase("nativeInputs") { n, p in
            CoverSingleRoot(root: CoverNativeInputs(child: CoverProjected(n: n, input: p))
                .frame(width: 80, height: 44)).frame(width: 100, height: 60)
        },
        CoverCase("inputs") { n, p in
            CoverSingleRoot(root: CoverInputs(child: CoverProjected(n: n, input: p))
                .frame(width: 80, height: 44)).frame(width: 100, height: 60)
        },
        CoverCase("nativeVisual") { n, p in
            ZStack {
                CoverVisualLeaf(n: n, input: p).fixedSize().scaleEffect(0.95).offset(x: 2, y: CGFloat(n))
                    .frame(width: 48, height: 48).clipped()
            }
        },
        CoverCase("nativeSwitch") { n, p in
            ZStack {
                CoverVisualLeaf(n: n, input: p).fixedSize().modifier(CoverSwitch(n: n))
                    .frame(width: 48, height: 48).clipped()
            }
        },
        CoverCase("visual") { n, p in
            // FlashcardMarkdownContent ab64016, fixed size, scale then offset.
            ZStack {
                CoverVisualLeaf(n: n, input: p).fixedSize().visualEffect { (effect: CCEmptyVisualEffect, g: GeometryProxy) in
                    effect.scaleEffect(0.95).offset(x: min(2, g.size.width), y: CGFloat(n))
                }.frame(width: 48, height: 48).clipped()
            }
        },
        CoverCase("scrollEffect") { n, _ in
            ScrollView(.horizontal) {
                Text(verbatim: "\(n)").modifier(CoverWheel())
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
            ScrollView(.horizontal) { HStack { if n != 1 { Button("A") {} }; Button("B") {} } }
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
            // MessageWidgetContent b215e0a, the measured output is CGFloat?.
            Button("A") {}.buttonStyle(.plain).accessibilityElement(children: .combine)
                .frame(width: CGFloat(70+n))
                .onGeometryChange(for: CGFloat?.self, of: { $0.size.width }) { _, _ in }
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
            Text(verbatim: "\(n)").modifier(CoverPush(n: n))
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
        let _ = routes.content(routes.data[0])
        let _ = pins.content(pins.data[0])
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
