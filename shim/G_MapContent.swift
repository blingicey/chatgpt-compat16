import SwiftUI
import MapKit

public struct CCMKInputs {}
public struct CCMKOutputs {}

// _MapKit_SwiftUI 44-54. Keep requirement order even though 16 has no
// renderer. Use a self body for inert leaves; no Never body is evaluated.
@MainActor @preconcurrency public protocol CCMKContent {
    associatedtype Body: CCMKContent
    var body: Body { get }
    static func _makeMapContent(content: _GraphValue<Self>, inputs: CCMKInputs) -> CCMKOutputs
    static func _mapContentCount(inputs: CCMKInputs) -> Int?
}
extension CCMKContent {
    public static func _makeMapContent(content: _GraphValue<Self>, inputs: CCMKInputs) -> CCMKOutputs {
        CCMKOutputs()
    }
    public static func _mapContentCount(inputs: CCMKInputs) -> Int? { 0 }
    public func tag<V: Hashable>(_ tag: V) -> some CCMKContent { self }
    public func stroke<S: ShapeStyle>(_ style: S, style strokeStyle: StrokeStyle) -> some CCMKContent { self }
}

// SDK 878: client initializes this frozen tuple directly.
@frozen public struct CCMKTuple<T>: CCMKContent {
    public var value: T
    public var body: Self { self }
}
public struct CCMKPolyline: CCMKContent {
    nonisolated public init(_ polyline: MKPolyline) {}
    public var body: Self { self }
}
public struct CCMKAnnotation<Label: View, Content: View>: CCMKContent {
    public init<S: StringProtocol>(_ title: S, coordinate: CLLocationCoordinate2D,
                                  anchor: UnitPoint, content: () -> Content) where Label == Text {}
    public var body: Self { self }
}
public struct CCMKUserAnnotation<Content: View>: CCMKContent {
    public init(anchor: UnitPoint, content: @escaping () -> Content) {}
    public var body: Self { self }
}
