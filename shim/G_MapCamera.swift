import SwiftUI
import MapKit

// _MapKit_SwiftUI 693-751. In particular Ma, Mn and Equatable.Mc must be
// usable without constructing a map, a view graph or a location manager.
public struct CCMKCameraPosition: Equatable {
    private var area: MKCoordinateRegion?
    private var heading = false
    public private(set) var followsUserLocation = false

    public static var automatic: Self { Self() }
    public static func region(_ region: MKCoordinateRegion) -> Self { Self(area: region) }
    public static func userLocation(followsHeading: Bool, fallback: Self) -> Self {
        var p = fallback
        p.followsUserLocation = true
        p.heading = followsHeading
        return p
    }
    public var positionedByUser: Bool { false }
    public var region: MKCoordinateRegion? { followsUserLocation ? nil : area }
    public static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.followsUserLocation == rhs.followsUserLocation, lhs.heading == rhs.heading else { return false }
        switch (lhs.area, rhs.area) {
        case (nil, nil): return true
        case let (a?, b?):
            return a.center.latitude == b.center.latitude && a.center.longitude == b.center.longitude
                && a.span.latitudeDelta == b.span.latitudeDelta && a.span.longitudeDelta == b.span.longitudeDelta
        default: return false
        }
    }
}

public struct CCMKCameraBounds {}
public struct CCMKCamera {
    public var heading: Double
}
public struct CCMKCameraUpdateContext {
    public let camera: CCMKCamera
    public let region: MKCoordinateRegion
    public let rect: MKMapRect
}
public struct CCMKCameraUpdateFrequency {
    public static var continuous: Self { Self() }
}
public struct CCMKPointOfInterestCategories {
    public static var excludingAll: Self { Self() }
}
public struct CCMKStyle {
    public struct Elevation {
        public static var automatic: Self { Self() }
    }
    public struct StandardEmphasis {
        public static var automatic: Self { Self() }
    }
    public static func standard(elevation: Elevation, emphasis: StandardEmphasis,
                                pointsOfInterest: CCMKPointOfInterestCategories, showsTraffic: Bool) -> Self {
        Self()
    }
}

extension MapInteractionModes {
    public static var g16_rotate: Self { [] }
}
extension View {
    @MainActor @preconcurrency public func mapStyle(_ value: CCMKStyle) -> some View { self }
    @MainActor @preconcurrency public func onMapCameraChange(frequency: CCMKCameraUpdateFrequency,
        _ action: @escaping (CCMKCameraUpdateContext) -> Void) -> some View { self }
}
