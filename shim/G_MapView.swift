import SwiftUI
import MapKit

// The app still imports Map.Mn, Map:View and MapInteractionModes from the
// system. Preserve those types. The old region initializer produces a Map
// whose content is _DefaultMapContent. A single-field adapter preserves
// that field's size/alignment/ownership if stored inline in the parent.
public struct CCMKContentView<SelectionValue: Hashable, Content: CCMKContent>: View {
    private let original: _DefaultMapContent
    public var body: some View { original }
}

@MainActor private struct CCMapInput {
    let region: Binding<MKCoordinateRegion>?
    let modes: MapInteractionModes
    init(_ position: Binding<CCMKCameraPosition>, _ modes: MapInteractionModes) {
        self.modes = modes
        guard let initial = position.wrappedValue.region else {
            self.region = nil
            return
        }
        // Retain the initial region while SwiftUI switches
        // from a region to automatic or user-location mode. A stale gesture
        // must not replace a newer non-region request.
        self.region = Binding(get: { position.wrappedValue.region ?? initial }, set: { next, transaction in
            guard let current = position.wrappedValue.region else { return }
            guard !CCMapInput.isFit(next, of: current) else { return }
            position.transaction(transaction).wrappedValue = .region(next)
        })
    }

    // MKMapView widens the requested region to the shape of its view and the
    // iOS 16 Map reports that back. It is the app's own region, not a move by
    // the user: same centre, one span kept, the other one larger.
    static func isFit(_ next: MKCoordinateRegion, of asked: MKCoordinateRegion) -> Bool {
        let lat = asked.span.latitudeDelta, lon = asked.span.longitudeDelta
        guard lat > 0, lon > 0 else { return false }
        guard abs(next.center.latitude - asked.center.latitude) <= lat * 1e-3,
              abs(next.center.longitude - asked.center.longitude) <= lon * 1e-3 else { return false }
        let a = next.span.latitudeDelta / lat, b = next.span.longitudeDelta / lon
        return min(a, b) >= 0.999 && min(a, b) <= 1.02
    }
}

extension Map {
    @MainActor @preconcurrency
    public init<S: Hashable, C: CCMKContent>(position: Binding<CCMKCameraPosition>,
        bounds: CCMKCameraBounds?, interactionModes: MapInteractionModes,
        selection: Binding<S?>, scope: Namespace.ID?, content: () -> C)
        where Content == CCMKContentView<S, C> {
        // Do not request location access, or evaluate map-only builders.
        let input = CCMapInput(position, interactionModes)
        let original: Map<_DefaultMapContent>
        if let region = input.region {
            original = Map<_DefaultMapContent>(coordinateRegion: region, interactionModes: input.modes,
                           showsUserLocation: false, userTrackingMode: nil)
        } else {
            original = Map<_DefaultMapContent>(mapRect: .constant(.world), interactionModes: input.modes,
                           showsUserLocation: false, userTrackingMode: nil)
        }
        self = unsafeBitCast(original, to: Self.self)
    }
}

#if targetEnvironment(simulator)
private final class CCMapWrites {
    var count = 0
}

// Exercise the cast's actual View witness with a live binding. No location
// request or map tile response is needed to find the underlying UIKit view.
private struct CCMapFixture: View {
    @State var position: CCMKCameraPosition
    let writes: CCMapWrites
    var body: some View {
        let binding = Binding(get: { position }, set: { next in
            writes.count += 1
            position = next
        })
        return Map<CCMKContentView<Int, CCMKTuple<()>>>(position: binding,
            bounds: nil, interactionModes: [.pan, .zoom],
            selection: Binding<Int?>.constant(nil), scope: nil) {
                CCMKTuple<()>(value: ())
            }.frame(width: 260, height: 200)
    }
}

@MainActor @_cdecl("cc_selftest_map")
public func cc_selftest_map() {
    let log = CCRoundLog("map", afterHost: true)
    let a = MKCoordinateRegion(center: .init(latitude: 1, longitude: 2),
                               span: .init(latitudeDelta: 3, longitudeDelta: 4))
    let b = MKCoordinateRegion(center: .init(latitude: 5, longitude: 6),
                               span: .init(latitudeDelta: 7, longitudeDelta: 8))
    var position = CCMKCameraPosition.region(a)
    let binding = Binding(get: { position }, set: { position = $0 })
    let input = CCMapInput(binding, [.pan, .zoom])
    log.check(input.modes == [.pan, .zoom], "modes", "pan and zoom", "flags=\(input.modes.rawValue)")
    log.check(input.region?.wrappedValue.center.latitude == 1, "center", "initial latitude", "region=\(input.region != nil)")
    position = .region(b)
    log.check(input.region?.wrappedValue.span.longitudeDelta == 8, "update", "new span", "region=\(input.region != nil)")
    input.region?.wrappedValue = a
    log.check(position == .region(a), "writeback", "position restored", "restored=\(position == .region(a))")
    var fit = a
    fit.span.longitudeDelta = 9
    input.region?.wrappedValue = fit
    log.check(position == .region(a), "fit", "widened copy of the app's region is not written", "kept=\(position == .region(a))")
    var moved = a
    moved.center.longitude = 2.5
    input.region?.wrappedValue = moved
    log.check(position == .region(moved), "pan", "moved centre is written", "written=\(position == .region(moved))")
    var zoomed = moved
    zoomed.span = .init(latitudeDelta: 1.5, longitudeDelta: 2)
    input.region?.wrappedValue = zoomed
    log.check(position == .region(zoomed), "zoom", "smaller span is written", "written=\(position == .region(zoomed))")
    position = .automatic
    input.region?.wrappedValue = b
    let automatic = CCMapInput(binding, [.zoom])
    log.check(automatic.region == nil && automatic.modes == [.zoom], "automatic",
              "world with zoom", "flags=\(automatic.modes.rawValue)")
    let writes = CCMapWrites()
    let card = CCMapFixture(position: .region(a), writes: writes)
    _ = log.host(card, staged: true) { window in
        log.afterInitialLayout(in: window) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                let first = writes.count
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    let map = CCRoundLog.find(MKMapView.self, in: window)
                    log.check(map?.window === window && map?.bounds.isEmpty == false,
                              "mounted", "MKMapView with bounds", "present=\(map != nil)")
                    log.check(first == 0 && writes.count == 0, "quiet", "no write without a touch",
                              "writes=\(first),\(writes.count)")
                    log.done()
                }
            }
        }
    }
}
#endif

extension ForEach where Content: CCMKContent {
    @MainActor
    public init(_ data: Data, content: @escaping (Data.Element) -> Content)
        where ID == Data.Element.ID, Data.Element: Identifiable {
        // Preserve the system's private ID generator, then replace the
        // builder before it can be invoked. Both specializations store
        // Data and a thick function (SwiftUICore 15006-15009).
        let original = ForEach<Data, ID, EmptyView>(data, id: \.id) { _ in EmptyView() }
        self = unsafeBitCast(original, to: Self.self)
        self.content = content
    }
}
