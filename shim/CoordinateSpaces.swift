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

/// Notes, per thread, that a position inside the nearest scroll view was asked for and could not be answered.
/// A visual effect computed from such a value would be off by the scroll view's own position (the navigation bar).
enum CCScrollSpaceUse {
    private static let key: pthread_key_t = { var k = pthread_key_t(); pthread_key_create(&k, nil); return k }()
    static func note() { pthread_setspecific(key, UnsafeRawPointer(bitPattern: 1)) }
    /// The value of `make`, or nil if it depends on the scroll view's space.
    static func known<T>(_ make: () -> T) -> T? {
        let outer = pthread_getspecific(key)
        pthread_setspecific(key, nil)
        defer { pthread_setspecific(key, outer) }
        let value = make()
        return pthread_getspecific(key) == nil ? value : nil
    }
}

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
        if let named = space as? CCNamedCoordinateSpace, named.name == AnyHashable(ccScrollViewSpaceName) { CCScrollSpaceUse.note() }
        return frame(in: space.coordinateSpace)
    }
    // iOS 16 cannot measure another view's bounds from here; callers treat nil as "not available".
    public func bounds(of space: CCNamedCoordinateSpace) -> CGRect? {
        if space.name == AnyHashable(ccScrollViewSpaceName) { CCScrollSpaceUse.note() }
        return nil
    }
}
