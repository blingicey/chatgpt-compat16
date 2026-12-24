import SwiftUI
import MapKit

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
