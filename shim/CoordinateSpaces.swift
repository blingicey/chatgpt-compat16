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

// iOS 17 has real spaces for the scroll views around a view. iOS 16 has none: these names are not declared anywhere, so
// SwiftUI resolves them like .global. Effects get the real answer from the UIScrollViews (CCScrollSpaceUse).
let ccScrollViewSpaceName = "GPTCompat16.scrollView"
enum CCScrollSpace: String {
    case nearest = "", vertical = ".vertical", horizontal = ".horizontal"
    init?(_ space: CCNamedCoordinateSpace) {
        guard let name = space.name.base as? String, name.hasPrefix(ccScrollViewSpaceName) else { return nil }
        self.init(rawValue: String(name.dropFirst(ccScrollViewSpaceName.count)))
    }
    var name: AnyHashable { AnyHashable(ccScrollViewSpaceName + rawValue) }
}

/// The SwiftUI scroll views around a view, innermost first. As on iOS 18, a List is not one, and neither is anything
/// outside the view's own hosting view: SwiftUI content in a UIKit scroll view always has a hosting view of its own.
final class CCNearScroll {
    private struct Weak { weak var view: UIScrollView? }
    private let all: [Weak]
    init(around view: UIView) {
        var found: [Weak] = [], next = view.superview
        while let v = next {
            if v is UITableView || v is UICollectionView { break }
            if let s = v as? UIScrollView { found.append(Weak(view: s)) }
            else if NSStringFromClass(type(of: v)).contains("_UIHostingView") { break }
            next = v.superview
        }
        all = found
    }
    var views: [UIScrollView] { all.compactMap(\.view) }
    static func axes(_ s: UIScrollView) -> Axis.Set {
        let i = s.adjustedContentInset
        var a: Axis.Set = []
        if s.alwaysBounceVertical || s.contentSize.height + i.top + i.bottom > s.bounds.height + 1 { a.insert(.vertical) }
        if s.alwaysBounceHorizontal || s.contentSize.width + i.left + i.right > s.bounds.width + 1 { a.insert(.horizontal) }
        guard a.isEmpty else { return a }
        // Everything fits and nothing bounces. SwiftUI hugs the content across the axis, so the free space is along it.
        return s.bounds.width - i.left - i.right - s.contentSize.width > 1 ? .horizontal : .vertical
    }
    func view(_ space: CCScrollSpace) -> UIScrollView? {
        switch space {
        case .nearest: return views.first
        case .vertical: return views.first { Self.axes($0).contains(.vertical) }
        case .horizontal: return views.first { Self.axes($0).contains(.horizontal) }
        }
    }
    /// What the scroll view shows between its insets and margins, in global coordinates (measured on iOS 18:
    /// native/ScrollSpaces.swift).
    static func viewport(_ s: UIScrollView) -> CGRect { s.convert(s.bounds, to: nil).inset(by: s.adjustedContentInset) }
}

/// While an effect is computed: the scroll views around its view, and whether it asked for them before they were known.
enum CCScrollSpaceUse {
    private final class Context { let near: CCNearScroll?; var missing = false; init(_ n: CCNearScroll?) { near = n } }
    private static let key: pthread_key_t = { var k = pthread_key_t(); pthread_key_create(&k, nil); return k }()
    private static var current: Context? { pthread_getspecific(key).map { Unmanaged<Context>.fromOpaque($0).takeUnretainedValue() } }
    /// The value of `make`, or nil if it needs scroll views that are not known yet.
    static func known<T>(_ near: CCNearScroll?, _ make: () -> T) -> T? {
        let c = Context(near), outer = pthread_getspecific(key)
        return withExtendedLifetime(c) {
            pthread_setspecific(key, Unmanaged.passUnretained(c).toOpaque())
            defer { pthread_setspecific(key, outer) }
            let value = make()
            return c.missing ? nil : value
        }
    }
    static func view(_ space: CCScrollSpace) -> UIScrollView? {
        guard let c = current else { return nil }
        if c.near == nil { c.missing = true }
        return c.near?.view(space)
    }
}

extension CCCoordinateSpaceProtocol where Self == CCNamedCoordinateSpace {
    public static func named<N: Hashable>(_ name: N) -> CCNamedCoordinateSpace { CCNamedCoordinateSpace(name: AnyHashable(name)) }
    public static var scrollView: CCNamedCoordinateSpace { CCNamedCoordinateSpace(name: CCScrollSpace.nearest.name) }
    public static func scrollView(axis: Axis) -> CCNamedCoordinateSpace { CCNamedCoordinateSpace(name: (axis == .vertical ? CCScrollSpace.vertical : .horizontal).name) }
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
        guard let named = space as? CCNamedCoordinateSpace, let scroll = CCScrollSpace(named) else { return frame(in: space.coordinateSpace) }
        let f = frame(in: .global)
        guard let v = CCScrollSpaceUse.view(scroll) else { return f }
        let port = CCNearScroll.viewport(v)
        return f.offsetBy(dx: -port.minX, dy: -port.minY)
    }
    // iOS 16 cannot measure another view's bounds from here; callers treat nil as "not available".
    public func bounds(of space: CCNamedCoordinateSpace) -> CGRect? {
        guard let scroll = CCScrollSpace(space), let v = CCScrollSpaceUse.view(scroll) else { return nil }
        let f = frame(in: .global)
        return CCNearScroll.viewport(v).offsetBy(dx: -f.minX, dy: -f.minY)
    }
}
