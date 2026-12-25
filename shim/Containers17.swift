// iOS 18 container API (Subview, SubviewsCollection, ContainerValues, Group(subviews:), ForEach(subviews:)),
// rebuilt on iOS 16's public _VariadicView. ForEach(subviews:)/(sections:) need their element list at init
// time. Split direct static children and keep dynamic or opaque input intact on iOS 16.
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

// Static rows have no variadic child from which to read traits. Capture
// only our own typed container modifiers before erasing the view.
private protocol CCValueWriter {
    func write(into values: inout CCContainerValues)
}
extension CC_ContainerValueWritingModifier: CCValueWriter {
    fileprivate func write(into values: inout CCContainerValues) {
        values[keyPath: keyPath] = value
    }
}
private protocol CCStaticValues {
    var ccValues: CCContainerValues { get }
}
private func ccValuesOf(_ view: Any) -> CCContainerValues {
    (view as? any CCStaticValues)?.ccValues ?? CCContainerValues()
}
extension ModifiedContent: CCStaticValues where Modifier: CCValueWriter {
    fileprivate var ccValues: CCContainerValues {
        var values = ccValuesOf(content)
        modifier.write(into: &values)
        return values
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
    var values = CCContainerValues()
    public var id: ID {
        switch src {
        case .child(let c): return ID(raw: c.id)
        case .view(_, let i): return ID(raw: i)
        }
    }
    public var containerValues: CCContainerValues {
        var cv = values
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
func ccWhole<V: View>(_ v: V) -> CCSubview {
    CCSubview(src: .view(AnyView(v), AnyHashable("GPTCompat16.subviews")), values: ccValuesOf(v))
}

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

// A direct TupleView exposes static positions without evaluating View.body.
// Do not treat a conditional or a dynamic collection as one static row.
private protocol CCVariableChildren {}
extension ForEach: CCVariableChildren {}
extension Group: CCVariableChildren {}
extension Optional: CCVariableChildren {}
extension AnyView: CCVariableChildren {}
extension _ConditionalContent: CCVariableChildren {}
extension ModifiedContent: CCVariableChildren where Content: CCVariableChildren {}

private protocol CCStaticTuple {
    var ccStaticMembers: [(Int, any View)]? { get }
}
extension TupleView: CCStaticTuple {
    fileprivate var ccStaticMembers: [(Int, any View)]? {
        let tuple = Mirror(reflecting: value)
        guard tuple.displayStyle == .tuple else { return nil }
        var result: [(Int, any View)] = []
        for (index, member) in tuple.children.enumerated() {
            guard !(member.value is any CCVariableChildren),
                  !(member.value is any CCStaticTuple),
                  let child = member.value as? any View else { return nil }
            if !(child is EmptyView) { result.append((index, child)) }
        }
        return result
    }
}

// A header or footer that is a nil Optional draws nothing and counts as empty.
private func ccStaticEdgeSubviews<V: View>(_ view: V) -> [CCSubview] {
    let m = Mirror(reflecting: view)
    if m.displayStyle == .optional && m.children.isEmpty { return [] }
    return ccStaticSubviews(view)
}

private func ccStaticSubviews<V: View>(_ view: V) -> [CCSubview] {
    if V.self == EmptyView.self { return [] }
    guard let members = (view as? any CCStaticTuple)?.ccStaticMembers else { return [ccWhole(view)] }
    return members.map { index, child in
        CCSubview(src: .view(AnyView(child), AnyHashable(index)), values: ccValuesOf(child))
    }
}

public struct CCSectionConfiguration: Identifiable {
    public struct ID: Hashable { let raw: AnyHashable }
    public let id: ID
    public fileprivate(set) var containerValues = CCContainerValues()
    public let header: CCSubviewsCollection
    public let content: CCSubviewsCollection
    public let footer: CCSubviewsCollection
}

// A mixed or unfamiliar section shape must keep the entire input intact.
// Validate all three fields separately even when they share one view type.
private protocol CCStaticSection {
    func ccSection(at index: Int) -> CCSectionConfiguration?
}
extension Section: CCStaticSection where Parent: View, Content: View, Footer: View {
    fileprivate func ccSection(at index: Int) -> CCSectionConfiguration? {
        let fields = Mirror(reflecting: self)
        guard let header = fields.descendant("header") as? Parent,
              let content = fields.descendant("content") as? Content,
              let footer = fields.descendant("footer") as? Footer else { return nil }
        return CCSectionConfiguration(id: .init(raw: AnyHashable(index)),
                                      header: .init(items: ccStaticEdgeSubviews(header)),
                                      content: .init(items: ccStaticSubviews(content)),
                                      footer: .init(items: ccStaticEdgeSubviews(footer)))
    }
}

extension CCSection: CCStaticSection where Parent: View, Content: View, Footer: View {
    fileprivate func ccSection(at index: Int) -> CCSectionConfiguration? {
        CCSectionConfiguration(id: .init(raw: AnyHashable(index)),
                               header: .init(items: ccStaticEdgeSubviews(header)),
                               content: .init(items: ccStaticSubviews(content)),
                               footer: .init(items: ccStaticEdgeSubviews(footer)))
    }
}

extension ModifiedContent: CCStaticSection where Content: CCStaticSection, Modifier: CCValueWriter {
    fileprivate func ccSection(at index: Int) -> CCSectionConfiguration? {
        guard var section = content.ccSection(at: index) else { return nil }
        modifier.write(into: &section.containerValues)
        return section
    }
}

private func ccStaticSections<V: View>(_ view: V) -> [CCSectionConfiguration] {
    let members: [(Int, any View)] = (view as? any CCStaticTuple)?.ccStaticMembers ?? [(0, view)]
    var result: [CCSectionConfiguration] = []
    for (index, child) in members {
        guard let section = (child as? any CCStaticSection)?.ccSection(at: index) else {
            let whole = ccWhole(view)
            return [CCSectionConfiguration(id: .init(raw: whole.id.raw), header: .init(items: []),
                                           content: .init(items: [whole]), footer: .init(items: []))]
        }
        result.append(section)
    }
    return result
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
        self.init(CCForEachSubviewCollection<Content>(items: ccStaticSubviews(view)), id: \.id, content: content)
    }
    public init<V: View>(sections view: V, @ViewBuilder content: @escaping (CCSectionConfiguration) -> Content)
        where Data == CCForEachSectionCollection<Content>, ID == CCSectionConfiguration.ID, Content: View {
        self.init(CCForEachSectionCollection<Content>(items: ccStaticSections(view)), id: \.id, content: content)
    }
}
