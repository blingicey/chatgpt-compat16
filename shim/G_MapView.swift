import SwiftUI
import MapKit

// The app still imports Map.Mn, Map:View and MapInteractionModes from the
// system. Preserve those types. The old region initializer produces a Map
// whose content is _DefaultMapContent. A single-field adapter preserves
// that field's size/alignment/ownership if stored inline in the parent.
public struct CCMKContentView<SelectionValue: Hashable, Content: CCMKContent>: View {
    private let original: _DefaultMapContent
    public var body: some View { EmptyView() }
}
extension Map {
    @MainActor @preconcurrency
    public init<S: Hashable, C: CCMKContent>(position: Binding<CCMKCameraPosition>,
        bounds: CCMKCameraBounds?, interactionModes: MapInteractionModes,
        selection: Binding<S?>, scope: Namespace.ID?, content: () -> C)
        where Content == CCMKContentView<S, C> {
        // Do not request location access, or evaluate map-only builders.
        let original = Map<_DefaultMapContent>(mapRect: .constant(.world),
            interactionModes: [], showsUserLocation: false, userTrackingMode: nil)
        self = unsafeBitCast(original, to: Self.self)
    }
}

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
