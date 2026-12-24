// iOS 18 container API (Subview, SubviewsCollection, ContainerValues, Group(subviews:), ForEach(subviews:)),
// rebuilt on iOS 16's public _VariadicView. ForEach(subviews:)/(sections:) need their element list at init
// time, which iOS 16 cannot provide, so they present the whole view as a single subview.
import SwiftUI

public protocol CCContainerValueKey {
    associatedtype Value
    static var defaultValue: Self.Value { get }
}

// A SwiftUI trait is identified by its key type. Two Bool-valued keys must
// produce different traits or a later write replaces the earlier one.
private struct CCCVTrait<Key: CCContainerValueKey>: _ViewTraitKey {
    static var defaultValue: Key.Value { Key.defaultValue }
}
private struct CCCVEntry {
    let value: Any
    let apply: @MainActor (AnyView) -> AnyView
}

public struct CCContainerValues {
    var store: [ObjectIdentifier: Any] = [:]
    var child: _VariadicView_Children.Element? = nil
    public subscript<Key: CCContainerValueKey>(key: Key.Type) -> Key.Value {
        get {
            if let entry = store[ObjectIdentifier(key)] as? CCCVEntry, let v = entry.value as? Key.Value { return v }
            if let c = child { return c[CCCVTrait<Key>.self] }
            return Key.defaultValue
        }
        set {
            store[ObjectIdentifier(key)] = CCCVEntry(value: newValue) { view in
                AnyView(view._trait(CCCVTrait<Key>.self, newValue))
            }
        }
    }
    public func tag<V: Hashable>(for type: V.Type) -> V? { nil }
    public func hasTag<V: Hashable>(_ tag: V) -> Bool { false }
}

@frozen public struct CC_ContainerValueWritingModifier<Value>: ViewModifier {
    public var keyPath: WritableKeyPath<CCContainerValues, Value>
    public var value: Value
    public init(keyPath: WritableKeyPath<CCContainerValues, Value>, value: Value) {
        self.keyPath = keyPath
        self.value = value
    }
    public func body(content: Content) -> some View {
        var cv = CCContainerValues()
        cv[keyPath: keyPath] = value
        var result = AnyView(content)
        for case let entry as CCCVEntry in cv.store.values { result = entry.apply(result) }
        return result
    }
}

extension View {
    public func containerValue<V>(_ keyPath: WritableKeyPath<CCContainerValues, V>, _ value: V) -> some View {
        modifier(CC_ContainerValueWritingModifier(keyPath: keyPath, value: value))
    }
}

public struct CCSubview: View, Identifiable {
    public struct ID: Hashable {
        let raw: AnyHashable
    }
    enum Source {
        case child(_VariadicView_Children.Element)
        case view(AnyView, AnyHashable)
    }
    let src: Source
    public var id: ID {
        switch src {
        case .child(let c): return ID(raw: c.id)
        case .view(_, let i): return ID(raw: i)
        }
    }
    public var containerValues: CCContainerValues {
        var cv = CCContainerValues()
        if case .child(let c) = src { cv.child = c }
        return cv
    }
    public var body: some View {
        switch src {
        case .child(let c): c
        case .view(let v, _): v
        }
    }
}

public struct CCSubviewsCollection: RandomAccessCollection, View {
    let items: [CCSubview]
    public typealias Element = CCSubview
    public typealias Index = Int
    public typealias Indices = Range<Int>
    public typealias SubSequence = CCSubviewsCollectionSlice
    public var startIndex: Int { 0 }
    public var endIndex: Int { items.count }
    public func index(before i: Int) -> Int { i - 1 }
    public func index(after i: Int) -> Int { i + 1 }
    public subscript(index: Int) -> CCSubview { items[index] }
    public subscript(bounds: Range<Int>) -> CCSubviewsCollectionSlice { CCSubviewsCollectionSlice(items: items, range: bounds) }
    public var body: some View { ForEach(items) { $0 } }
}

public struct CCSubviewsCollectionSlice: RandomAccessCollection, View {
    let items: [CCSubview]
    let range: Range<Int>
    public typealias Element = CCSubview
    public typealias Index = Int
    public typealias Indices = Range<Int>
    public typealias SubSequence = CCSubviewsCollectionSlice
    public var startIndex: Int { range.lowerBound }
    public var endIndex: Int { range.upperBound }
    public subscript(index: Int) -> CCSubview { items[index] }
    public subscript(bounds: Range<Int>) -> CCSubviewsCollectionSlice { CCSubviewsCollectionSlice(items: items, range: bounds) }
    public var body: some View { ForEach(Array(items[range])) { $0 } }
}

func ccSubviews(_ children: _VariadicView.Children) -> CCSubviewsCollection {
    CCSubviewsCollection(items: children.map { CCSubview(src: .child($0)) })
}
func ccWhole<V: View>(_ v: V) -> CCSubview { CCSubview(src: .view(AnyView(v), AnyHashable("GPTCompat16.subviews"))) }

struct CCGroupRoot<Content: View>: _VariadicView_MultiViewRoot {
    let transform: (CCSubviewsCollection) -> Content
    func body(children: _VariadicView.Children) -> some View { transform(ccSubviews(children)) }
}

public struct CCGroupElementsOfContent<Subviews: View, Content: View>: View {
    let subviews: Subviews
    let transform: (CCSubviewsCollection) -> Content
    @MainActor @preconcurrency public var body: some View {
        _VariadicView.Tree(CCGroupRoot(transform: transform)) { subviews }
    }
}

extension Group {
    public init<Base: View, Result: View>(subviews view: Base, @ViewBuilder transform: @escaping (CCSubviewsCollection) -> Result)
        where Content == CCGroupElementsOfContent<Base, Result> {
        self.init { CCGroupElementsOfContent(subviews: view, transform: transform) }
    }
}

public struct CCForEachSubviewCollection<Content: View>: RandomAccessCollection {
    let items: [CCSubview]
    public typealias Element = CCSubview
    public typealias Index = Int
    public typealias Indices = Range<Int>
    public var startIndex: Int { 0 }
    public var endIndex: Int { items.count }
    public subscript(index: Int) -> CCSubview { items[index] }
}

public struct CCSectionConfiguration: Identifiable {
    public struct ID: Hashable { let raw: AnyHashable }
    let whole: CCSubview
    public var id: ID { ID(raw: whole.id.raw) }
    public var containerValues: CCContainerValues { CCContainerValues() }
    public var header: CCSubviewsCollection { CCSubviewsCollection(items: []) }
    public var footer: CCSubviewsCollection { CCSubviewsCollection(items: []) }
    public var content: CCSubviewsCollection { CCSubviewsCollection(items: [whole]) }
}

public struct CCForEachSectionCollection<Content: View>: RandomAccessCollection {
    let items: [CCSectionConfiguration]
    public typealias Element = CCSectionConfiguration
    public typealias Index = Int
    public typealias Indices = Range<Int>
    public var startIndex: Int { 0 }
    public var endIndex: Int { items.count }
    public subscript(index: Int) -> CCSectionConfiguration { items[index] }
}

extension ForEach {
    public init<V: View>(subviews view: V, @ViewBuilder content: @escaping (CCSubview) -> Content)
        where Data == CCForEachSubviewCollection<Content>, ID == CCSubview.ID, Content: View {
        self.init(CCForEachSubviewCollection<Content>(items: [ccWhole(view)]), id: \.id, content: content)
    }
    public init<V: View>(sections view: V, @ViewBuilder content: @escaping (CCSectionConfiguration) -> Content)
        where Data == CCForEachSectionCollection<Content>, ID == CCSectionConfiguration.ID, Content: View {
        self.init(CCForEachSectionCollection<Content>(items: [CCSectionConfiguration(whole: ccWhole(view))]), id: \.id, content: content)
    }
}
