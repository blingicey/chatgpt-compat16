// iOS 17 CoordinateSpaceProtocol and its Named/Local/Global types (aliased to CC*). None are @frozen, so the
// app only reaches them through metadata accessors and these entry points. Everything maps onto the iOS 16
// CoordinateSpace enum.
import SwiftUI

public protocol CCCoordinateSpaceProtocol {
    var coordinateSpace: CoordinateSpace { get }
}

public struct CCNamedCoordinateSpace: CCCoordinateSpaceProtocol, Equatable {
    let name: AnyHashable
    public var coordinateSpace: CoordinateSpace { .named(name) }
    public static func == (a: CCNamedCoordinateSpace, b: CCNamedCoordinateSpace) -> Bool { a.name == b.name }
}

public struct CCLocalCoordinateSpace: CCCoordinateSpaceProtocol {
    public init() {}
    public var coordinateSpace: CoordinateSpace { .local }
}

public struct CCGlobalCoordinateSpace: CCCoordinateSpaceProtocol {
    public init() {}
    public var coordinateSpace: CoordinateSpace { .global }
}

// iOS 17 has a real "nearest scroll view" space; iOS 16 has none. An undeclared name resolves like .global.
let ccScrollViewSpaceName = "GPTCompat16.scrollView"

extension CCCoordinateSpaceProtocol where Self == CCNamedCoordinateSpace {
    public static func named<N: Hashable>(_ name: N) -> CCNamedCoordinateSpace { CCNamedCoordinateSpace(name: AnyHashable(name)) }
    public static var scrollView: CCNamedCoordinateSpace { CCNamedCoordinateSpace(name: AnyHashable(ccScrollViewSpaceName)) }
    public static func scrollView(axis: Axis) -> CCNamedCoordinateSpace { scrollView }
}
extension CCCoordinateSpaceProtocol where Self == CCLocalCoordinateSpace {
    public static var local: CCLocalCoordinateSpace { CCLocalCoordinateSpace() }
}
extension CCCoordinateSpaceProtocol where Self == CCGlobalCoordinateSpace {
    public static var global: CCGlobalCoordinateSpace { CCGlobalCoordinateSpace() }
}

extension View {
    public func coordinateSpace(_ name: CCNamedCoordinateSpace) -> some View {
        coordinateSpace(name: name.name)
    }
    public func onTapGesture<S: CCCoordinateSpaceProtocol>(count: Int = 1, coordinateSpace: S = .local,
                                                           perform action: @escaping (CGPoint) -> Void) -> some View {
        onTapGesture(count: count, coordinateSpace: coordinateSpace.coordinateSpace, perform: action)
    }
    public func onContinuousHover<S: CCCoordinateSpaceProtocol>(coordinateSpace: S = .local,
                                                                perform action: @escaping (HoverPhase) -> Void) -> some View {
        onContinuousHover(coordinateSpace: coordinateSpace.coordinateSpace, perform: action)
    }
}

extension DragGesture {
    public init<S: CCCoordinateSpaceProtocol>(minimumDistance: CGFloat = 10, coordinateSpace: S = .local) {
        self.init(minimumDistance: minimumDistance, coordinateSpace: coordinateSpace.coordinateSpace)
    }
}

extension SpatialTapGesture {
    public init<S: CCCoordinateSpaceProtocol>(count: Int = 1, coordinateSpace: S = .local) {
        self.init(count: count, coordinateSpace: coordinateSpace.coordinateSpace)
    }
}

extension GeometryProxy {
    public func frame<S: CCCoordinateSpaceProtocol>(in space: S) -> CGRect {
        frame(in: space.coordinateSpace)
    }
    // iOS 16 cannot measure another view's bounds from here; callers treat nil as "not available".
    public func bounds(of space: CCNamedCoordinateSpace) -> CGRect? { nil }
}
