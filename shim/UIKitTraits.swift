// iOS 17 UIKit trait system clone (UITraitDefinition / UIMutableTraits / UITraitOverrides + system trait types).
// aliases.py SUBS: UIKit.UITrait* -> GPTCompat16.CCUITrait*, UIKit.UIMutableTraits -> CCUIMutableTraits.
// Protocol requirement ORDER must equal UIKit's (witness-table layout).
// iOS 16 behaviour: userInterfaceStyle overrides map to overrideUserInterfaceStyle; system traits are read
// from the real UITraitCollection; custom traits live only in our side tables (no propagation).
import UIKit
import ObjectiveC

// MARK: - protocols

public protocol CCUITraitDefinition {
    associatedtype Value
    static var defaultValue: Value { get }
    static var identifier: String { get }
    static var name: String { get }
    static var affectsColorAppearance: Bool { get }
    static var _defaultValueRepresentsUnspecified: Bool { get }
    static var _isPrivate: Bool { get }
}

extension CCUITraitDefinition {
    public static var identifier: String { String(reflecting: Self.self) }
    public static var name: String { String(describing: Self.self) }
    public static var affectsColorAppearance: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { false }
    public static var _isPrivate: Bool { false }
}

public protocol CC_UICustomRawRepresentableTraitDefinition: CCUITraitDefinition {
    associatedtype _CustomRawValue
    static func _customRawValue(for value: Value) -> _CustomRawValue
    static func _value(from customRawValue: _CustomRawValue) -> Value?
}

public protocol CCUIMutableTraits {
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == CGFloat { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == CGFloat? { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Double { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Double? { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Int { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Int? { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Bool { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CC_UICustomRawRepresentableTraitDefinition { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CC_UICustomRawRepresentableTraitDefinition, T._CustomRawValue == CGFloat { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CC_UICustomRawRepresentableTraitDefinition, T._CustomRawValue == Double { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CC_UICustomRawRepresentableTraitDefinition, T._CustomRawValue == Int { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value: RawRepresentable { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value: RawRepresentable, T.Value.RawValue == CGFloat { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value: RawRepresentable, T.Value.RawValue == Double { get set }
    subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value: RawRepresentable, T.Value.RawValue == Int { get set }
}

// MARK: - system traits

public struct CCUITraitUserInterfaceIdiom: CCUITraitDefinition { public static let defaultValue = UIUserInterfaceIdiom.unspecified }
public struct CCUITraitUserInterfaceStyle: CCUITraitDefinition {
    public static let defaultValue = UIUserInterfaceStyle.unspecified
    public static var affectsColorAppearance: Bool { true }
}
public struct CCUITraitLayoutDirection: CCUITraitDefinition { public static let defaultValue = UITraitEnvironmentLayoutDirection.unspecified }
public struct CCUITraitDisplayScale: CCUITraitDefinition { public static let defaultValue: CGFloat = 0 }
public struct CCUITraitHorizontalSizeClass: CCUITraitDefinition { public static let defaultValue = UIUserInterfaceSizeClass.unspecified }
public struct CCUITraitVerticalSizeClass: CCUITraitDefinition { public static let defaultValue = UIUserInterfaceSizeClass.unspecified }
public struct CCUITraitPreferredContentSizeCategory: CCUITraitDefinition { public static let defaultValue = UIContentSizeCategory.unspecified }
public struct CCUITraitDisplayGamut: CCUITraitDefinition { public static let defaultValue = UIDisplayGamut.unspecified }
public struct CCUITraitAccessibilityContrast: CCUITraitDefinition {
    public static let defaultValue = UIAccessibilityContrast.unspecified
    public static var affectsColorAppearance: Bool { true }
}
public struct CCUITraitUserInterfaceLevel: CCUITraitDefinition {
    public static let defaultValue = UIUserInterfaceLevel.unspecified
    public static var affectsColorAppearance: Bool { true }
}
public struct CCUITraitLegibilityWeight: CCUITraitDefinition { public static let defaultValue = UILegibilityWeight.unspecified }
public struct CCUITraitTypesettingLanguage: CCUITraitDefinition { public static let defaultValue: Locale.Language? = nil }

private let ccStyle = ObjectIdentifier(CCUITraitUserInterfaceStyle.self)
private enum CCTraitMutationSource {}
private let ccMutationSource = ObjectIdentifier(CCTraitMutationSource.self)

// MARK: - UITraitOverrides (also the mutable-traits container for UITraitCollection(mutations:))

public struct CCUITraitOverrides: CCUIMutableTraits {
    var values: [ObjectIdentifier: Any] = [:]
    init() {}

    func get<T: CCUITraitDefinition>(_ t: T.Type) -> T.Value {
        if let raw = values[ObjectIdentifier(t)], let value = raw as? T.Value { return value }
        if let source = values[ccMutationSource] as? UITraitCollection { return source.ccValue(t) }
        return T.defaultValue
    }
    mutating func set<T: CCUITraitDefinition>(_ t: T.Type, _ v: T.Value) { values[ObjectIdentifier(t)] = v }

    public func contains(_ trait: any CCUITraitDefinition.Type) -> Bool { values[ObjectIdentifier(trait)] != nil }
    public mutating func remove(_ trait: any CCUITraitDefinition.Type) { values[ObjectIdentifier(trait)] = nil }

    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == CGFloat { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == CGFloat? { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Double { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Double? { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Int { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Int? { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Bool { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CC_UICustomRawRepresentableTraitDefinition { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CC_UICustomRawRepresentableTraitDefinition, T._CustomRawValue == CGFloat { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CC_UICustomRawRepresentableTraitDefinition, T._CustomRawValue == Double { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CC_UICustomRawRepresentableTraitDefinition, T._CustomRawValue == Int { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value: RawRepresentable { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value: RawRepresentable, T.Value.RawValue == CGFloat { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value: RawRepresentable, T.Value.RawValue == Double { get { get(trait) } set { set(trait, newValue) } }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value: RawRepresentable, T.Value.RawValue == Int { get { get(trait) } set { set(trait, newValue) } }

    /// the iOS 16 trait collections for the system traits that were set
    var systemCollections: [UITraitCollection] {
        var r: [UITraitCollection] = []
        func v<T: CCUITraitDefinition>(_ t: T.Type) -> T.Value? { values[ObjectIdentifier(t)] as? T.Value }
        if let x = v(CCUITraitUserInterfaceStyle.self) { r.append(.init(userInterfaceStyle: x)) }
        if let x = v(CCUITraitUserInterfaceIdiom.self) { r.append(.init(userInterfaceIdiom: x)) }
        if let x = v(CCUITraitLayoutDirection.self) { r.append(.init(layoutDirection: x)) }
        if let x = v(CCUITraitDisplayScale.self) { r.append(.init(displayScale: x)) }
        if let x = v(CCUITraitHorizontalSizeClass.self) { r.append(.init(horizontalSizeClass: x)) }
        if let x = v(CCUITraitVerticalSizeClass.self) { r.append(.init(verticalSizeClass: x)) }
        if let x = v(CCUITraitPreferredContentSizeCategory.self) { r.append(.init(preferredContentSizeCategory: x)) }
        if let x = v(CCUITraitDisplayGamut.self) { r.append(.init(displayGamut: x)) }
        if let x = v(CCUITraitAccessibilityContrast.self) { r.append(.init(accessibilityContrast: x)) }
        if let x = v(CCUITraitUserInterfaceLevel.self) { r.append(.init(userInterfaceLevel: x)) }
        if let x = v(CCUITraitLegibilityWeight.self) { r.append(.init(legibilityWeight: x)) }
        return r
    }
    var style: UIUserInterfaceStyle? { values[ccStyle] as? UIUserInterfaceStyle }
}

// MARK: - UIMutableTraits convenience properties

extension CCUIMutableTraits {
    public var userInterfaceIdiom: UIUserInterfaceIdiom { get { self[CCUITraitUserInterfaceIdiom.self] } set { self[CCUITraitUserInterfaceIdiom.self] = newValue } }
    public var userInterfaceStyle: UIUserInterfaceStyle { get { self[CCUITraitUserInterfaceStyle.self] } set { self[CCUITraitUserInterfaceStyle.self] = newValue } }
    public var layoutDirection: UITraitEnvironmentLayoutDirection { get { self[CCUITraitLayoutDirection.self] } set { self[CCUITraitLayoutDirection.self] = newValue } }
    public var displayScale: CGFloat { get { self[CCUITraitDisplayScale.self] } set { self[CCUITraitDisplayScale.self] = newValue } }
    public var horizontalSizeClass: UIUserInterfaceSizeClass { get { self[CCUITraitHorizontalSizeClass.self] } set { self[CCUITraitHorizontalSizeClass.self] = newValue } }
    public var verticalSizeClass: UIUserInterfaceSizeClass { get { self[CCUITraitVerticalSizeClass.self] } set { self[CCUITraitVerticalSizeClass.self] = newValue } }
    public var preferredContentSizeCategory: UIContentSizeCategory { get { self[CCUITraitPreferredContentSizeCategory.self] } set { self[CCUITraitPreferredContentSizeCategory.self] = newValue } }
    public var displayGamut: UIDisplayGamut { get { self[CCUITraitDisplayGamut.self] } set { self[CCUITraitDisplayGamut.self] = newValue } }
    public var accessibilityContrast: UIAccessibilityContrast { get { self[CCUITraitAccessibilityContrast.self] } set { self[CCUITraitAccessibilityContrast.self] = newValue } }
    public var userInterfaceLevel: UIUserInterfaceLevel { get { self[CCUITraitUserInterfaceLevel.self] } set { self[CCUITraitUserInterfaceLevel.self] = newValue } }
    public var legibilityWeight: UILegibilityWeight { get { self[CCUITraitLegibilityWeight.self] } set { self[CCUITraitLegibilityWeight.self] = newValue } }
    public var typesettingLanguage: Locale.Language? { get { self[CCUITraitTypesettingLanguage.self] } set { self[CCUITraitTypesettingLanguage.self] = newValue } }
    @available(iOS 17, *)
    public var activeAppearance: UIUserInterfaceActiveAppearance { get { .unspecified } set {} }
    @available(iOS 17, *)
    public var imageDynamicRange: UIImage.DynamicRange { get { .unspecified } set {} }
}

// MARK: - UITraitCollection

private var ccCustomKey: UInt8 = 0

extension UITraitCollection {
    var ccCustom: [ObjectIdentifier: Any] {
        objc_getAssociatedObject(self, &ccCustomKey) as? [ObjectIdentifier: Any] ?? [:]
    }

    func ccValue<T: CCUITraitDefinition>(_ t: T.Type) -> T.Value {
        let id = ObjectIdentifier(t)
        let sys: Any?
        switch id {
        case ObjectIdentifier(CCUITraitUserInterfaceStyle.self): sys = userInterfaceStyle
        case ObjectIdentifier(CCUITraitUserInterfaceIdiom.self): sys = userInterfaceIdiom
        case ObjectIdentifier(CCUITraitLayoutDirection.self): sys = layoutDirection
        case ObjectIdentifier(CCUITraitDisplayScale.self): sys = displayScale
        case ObjectIdentifier(CCUITraitHorizontalSizeClass.self): sys = horizontalSizeClass
        case ObjectIdentifier(CCUITraitVerticalSizeClass.self): sys = verticalSizeClass
        case ObjectIdentifier(CCUITraitPreferredContentSizeCategory.self): sys = preferredContentSizeCategory
        case ObjectIdentifier(CCUITraitDisplayGamut.self): sys = displayGamut
        case ObjectIdentifier(CCUITraitAccessibilityContrast.self): sys = accessibilityContrast
        case ObjectIdentifier(CCUITraitUserInterfaceLevel.self): sys = userInterfaceLevel
        case ObjectIdentifier(CCUITraitLegibilityWeight.self): sys = legibilityWeight
        default: sys = ccCustom[id]
        }
        return sys as? T.Value ?? T.defaultValue
    }

    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition { ccValue(trait) }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == CGFloat { ccValue(trait) }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value == Bool { ccValue(trait) }
    public subscript<T>(trait: T.Type) -> T.Value where T: CCUITraitDefinition, T.Value: RawRepresentable, T.Value.RawValue == Int { ccValue(trait) }

    public var typesettingLanguage: Locale.Language? { ccCustom[ObjectIdentifier(CCUITraitTypesettingLanguage.self)] as? Locale.Language }

    public static var systemTraitsAffectingColorAppearance: [any CCUITraitDefinition.Type] {
        [CCUITraitUserInterfaceStyle.self, CCUITraitAccessibilityContrast.self, CCUITraitUserInterfaceLevel.self]
    }

    static func cc_make(base: UITraitCollection?, _ o: CCUITraitOverrides) -> UITraitCollection {
        var parts = (base.map { [$0] } ?? []) + o.systemCollections
        if parts.count < 2 { parts.insert(UITraitCollection(traitsFrom: []), at: 0) }
        var tc = UITraitCollection(traitsFrom: parts)
        if let base, tc === base {
            guard let data = try? NSKeyedArchiver.archivedData(withRootObject: base, requiringSecureCoding: true),
                  let copy = try? NSKeyedUnarchiver.unarchivedObject(ofClass: UITraitCollection.self, from: data),
                  copy !== base else { return base }
            tc = copy
        }
        var custom = base?.ccCustom ?? [:]
        for (k, v) in o.values { custom[k] = v }
        if !custom.isEmpty { objc_setAssociatedObject(tc, &ccCustomKey, custom, .OBJC_ASSOCIATION_RETAIN) }
        return tc
    }

    public convenience init(mutations: (inout any CCUIMutableTraits) -> Void) {
        var m: any CCUIMutableTraits = CCUITraitOverrides()
        mutations(&m)
        let built = UITraitCollection.cc_make(base: nil, (m as? CCUITraitOverrides) ?? CCUITraitOverrides())
        self.init(traitsFrom: [built])
        if let c = objc_getAssociatedObject(built, &ccCustomKey) { objc_setAssociatedObject(self, &ccCustomKey, c, .OBJC_ASSOCIATION_RETAIN) }
    }

    public func modifyingTraits(_ mutations: (inout any CCUIMutableTraits) -> Void) -> UITraitCollection {
        // Read through to the source until a trait is written. Keep the
        // overrides layout intact and merge only the caller's changes.
        var changes = CCUITraitOverrides()
        changes.values[ccMutationSource] = self
        var m: any CCUIMutableTraits = changes
        mutations(&m)
        guard var overrides = m as? CCUITraitOverrides else { return self }
        overrides.values.removeValue(forKey: ccMutationSource)
        return UITraitCollection.cc_make(base: self, overrides)
    }
}

// MARK: - traitOverrides on UIView / UIViewController / UIWindowScene

private var ccOverridesKey: UInt8 = 0

final class CCOverridesBox {
    var o = CCUITraitOverrides()

    // A native style may have been set independently. Clear it only
    // when a style previously supplied by this override is removed.
    func replace(_ next: CCUITraitOverrides) -> UIUserInterfaceStyle? {
        let old = o.style
        o = next
        // A repeated write of the same style is applied again: it reaches windows made since.
        if old == nil && next.style == nil { return nil }
        return next.style ?? .unspecified
    }
}

private func ccBox(_ obj: AnyObject) -> CCOverridesBox {
    if let b = objc_getAssociatedObject(obj, &ccOverridesKey) as? CCOverridesBox { return b }
    let b = CCOverridesBox()
    objc_setAssociatedObject(obj, &ccOverridesKey, b, .OBJC_ASSOCIATION_RETAIN)
    return b
}

extension UIView {
    public var traitOverrides: CCUITraitOverrides {
        get { ccBox(self).o }
        set { if let style = ccBox(self).replace(newValue) { overrideUserInterfaceStyle = style } }
    }
}

extension UIViewController {
    public var traitOverrides: CCUITraitOverrides {
        get { ccBox(self).o }
        set { if let style = ccBox(self).replace(newValue) { overrideUserInterfaceStyle = style } }
    }
}

extension UIWindowScene {
    public var traitOverrides: CCUITraitOverrides {
        get { ccBox(self).o }
        set {
            guard let style = ccBox(self).replace(newValue) else { return }
            for w in windows { w.overrideUserInterfaceStyle = style }
        }
    }
}

// MARK: - registerForTraitChanges

private var ccRegistrationKey: UInt8 = 0

private final class CCTraitRegistration: NSObject, NSCopying {
    let keys: Set<ObjectIdentifier>
    var previous: UITraitCollection
    var notify: ((NSObject, UITraitCollection) -> Void)?

    @MainActor init<TE: UITraitEnvironment>(_ owner: UITraitEnvironment, _ traits: [any CCUITraitDefinition.Type],
                                handler: @escaping (TE, UITraitCollection) -> Void) {
        keys = Set(traits.map { ObjectIdentifier($0) })
        previous = owner.traitCollection
        notify = { object, previous in
            if let typed = object as? TE { handler(typed, previous) }
        }
    }

    func copy(with zone: NSZone? = nil) -> Any { self }

    func update(_ owner: NSObject, _ next: UITraitCollection) {
        let old = previous
        previous = next // a callback may itself change the environment
        guard notify != nil, old !== next else { return }
        func wants<T: CCUITraitDefinition>(_ key: T.Type, _ changed: @autoclosure () -> Bool) -> Bool {
            keys.contains(ObjectIdentifier(key)) && changed()
        }
        if wants(CCUITraitUserInterfaceStyle.self, old.userInterfaceStyle != next.userInterfaceStyle)
            || wants(CCUITraitHorizontalSizeClass.self, old.horizontalSizeClass != next.horizontalSizeClass)
            || wants(CCUITraitVerticalSizeClass.self, old.verticalSizeClass != next.verticalSizeClass)
            || wants(CCUITraitPreferredContentSizeCategory.self, old.preferredContentSizeCategory != next.preferredContentSizeCategory)
            || wants(CCUITraitLayoutDirection.self, old.layoutDirection != next.layoutDirection)
            || wants(CCUITraitDisplayScale.self, old.displayScale != next.displayScale)
            || wants(CCUITraitDisplayGamut.self, old.displayGamut != next.displayGamut)
            || wants(CCUITraitAccessibilityContrast.self, old.accessibilityContrast != next.accessibilityContrast)
            || wants(CCUITraitLegibilityWeight.self, old.legibilityWeight != next.legibilityWeight)
            || wants(CCUITraitUserInterfaceIdiom.self, old.userInterfaceIdiom != next.userInterfaceIdiom)
            || wants(CCUITraitUserInterfaceLevel.self, old.userInterfaceLevel != next.userInterfaceLevel)
            || wants(CCUITraitTypesettingLanguage.self, old.typesettingLanguage != next.typesettingLanguage) {
            notify?(owner, old)
        }
    }
}

private final class CCRegistrationList {
    var items: [CCTraitRegistration] = []
}

@MainActor private func ccTraitsChanged(_ owner: NSObject) {
    guard let list = objc_getAssociatedObject(owner, &ccRegistrationKey) as? CCRegistrationList,
          let env = owner as? UITraitEnvironment else { return }
    for token in list.items { token.update(owner, env.traitCollection) }
}

// UIKit 16 notifies an environment via traitCollectionDidChange. Install only on the
// two base classes, and only when the first registration is made. Subclasses which
// don't call super cannot be observed here. Nothing is inserted in the view hierarchy.
@MainActor private let ccObserveTraitChanges: Void = {
    let selector = NSSelectorFromString("traitCollectionDidChange:")
    let styleSelector = NSSelectorFromString("setOverrideUserInterfaceStyle:")
    typealias Previous = @convention(c) (NSObject, Selector, UITraitCollection?) -> Void
    typealias SetStyle = @convention(c) (NSObject, Selector, Int) -> Void
    for cls: AnyClass in [UIView.self, UIViewController.self] {
        guard let method = class_getInstanceMethod(cls, selector) else { continue }
        let original = unsafeBitCast(method_getImplementation(method), to: Previous.self)
        let hook: @convention(block) (NSObject, UITraitCollection?) -> Void = { owner, old in
            original(owner, selector, old)
            ccTraitsChanged(owner)
        }
        let imp = imp_implementationWithBlock(hook)
        if !class_addMethod(cls, selector, imp, method_getTypeEncoding(method)) {
            method_setImplementation(method, imp)
        }
        // UIKit 16 can skip traitCollectionDidChange: on a plain UIView.
        // Observe explicit overrides too. The per-token previous collection
        // suppresses duplicates if the normal callback already fired.
        guard let setter = class_getInstanceMethod(cls, styleSelector) else { continue }
        let setStyle = unsafeBitCast(method_getImplementation(setter), to: SetStyle.self)
        let observe: @convention(block) (NSObject, Int) -> Void = { owner, style in
            setStyle(owner, styleSelector, style)
            ccTraitsChanged(owner)
        }
        let styleImp = imp_implementationWithBlock(observe)
        if !class_addMethod(cls, styleSelector, styleImp, method_getTypeEncoding(setter)) {
            method_setImplementation(setter, styleImp)
        }
    }
}()

@available(iOS 17, *)
@MainActor private func ccRegister<TE: UITraitEnvironment>(_ owner: NSObject & UITraitEnvironment,
    _ traits: [any CCUITraitDefinition.Type], _ handler: @escaping (TE, UITraitCollection) -> Void)
    -> any UITraitChangeRegistration {
    _ = ccObserveTraitChanges
    let list: CCRegistrationList
    if let found = objc_getAssociatedObject(owner, &ccRegistrationKey) as? CCRegistrationList {
        list = found
    } else {
        list = CCRegistrationList()
        objc_setAssociatedObject(owner, &ccRegistrationKey, list, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
    let token = CCTraitRegistration(owner, traits, handler: handler)
    list.items.append(token)
    // This imported @objc existential is one object pointer. The iOS 17 protocol
    // itself doesn't exist at runtime on 16, so do not attempt a dynamic cast.
    return unsafeBitCast(token, to: (any UITraitChangeRegistration).self)
}

@available(iOS 17, *)
private func ccUnregister(_ owner: NSObject, _ token: any UITraitChangeRegistration) {
    guard let list = objc_getAssociatedObject(owner, &ccRegistrationKey) as? CCRegistrationList else { return }
    let object = token as AnyObject
    list.items.removeAll { item in
        guard item === object else { return false }
        item.notify = nil
        return true
    }
    if list.items.isEmpty { objc_setAssociatedObject(owner, &ccRegistrationKey, nil, .OBJC_ASSOCIATION_ASSIGN) }
}

@available(iOS 17, *)
extension UIView {
    @discardableResult
    public func registerForTraitChanges<TE: UITraitEnvironment>(_ traits: [any CCUITraitDefinition.Type],
        handler: @escaping (TE, UITraitCollection) -> Void) -> any UITraitChangeRegistration {
        ccRegister(self, traits, handler)
    }
    public func unregisterForTraitChanges(_ registration: any UITraitChangeRegistration) { ccUnregister(self, registration) }
}

@available(iOS 17, *)
extension UIViewController {
    @discardableResult
    public func registerForTraitChanges<TE: UITraitEnvironment>(_ traits: [any CCUITraitDefinition.Type],
        handler: @escaping (TE, UITraitCollection) -> Void) -> any UITraitChangeRegistration {
        ccRegister(self, traits, handler)
    }
    public func unregisterForTraitChanges(_ registration: any UITraitChangeRegistration) { ccUnregister(self, registration) }
}

#if targetEnvironment(simulator)
@available(iOS 17, *)
@MainActor @_cdecl("cc_traits_smoke")
public func ccTraitsSmoke(_ view: UIView) -> Int32 {
    view.overrideUserInterfaceStyle = .light
    view.window?.layoutIfNeeded()
    let initial = view.traitCollection.userInterfaceStyle
    var style = 0, size = 0
    let token = ccRegister(view, [CCUITraitUserInterfaceStyle.self]) { (sender: UIView, old: UITraitCollection) in
        if sender === view && old.userInterfaceStyle == .light && sender.traitCollection.userInterfaceStyle == .dark { style += 1 }
    }
    let other = ccRegister(view, [CCUITraitHorizontalSizeClass.self]) { (_: UIView, _: UITraitCollection) in size += 1 }
    view.overrideUserInterfaceStyle = .dark
    view.window?.layoutIfNeeded()
    let updated = view.traitCollection.userInterfaceStyle
    ccUnregister(view, token)
    view.overrideUserInterfaceStyle = .light
    view.overrideUserInterfaceStyle = .dark
    ccUnregister(view, other)
    NSLog("[GPTCompat16] traits initial=%ld updated=%ld changes=%ld unrelated=%ld", initial.rawValue, updated.rawValue, style, size)
    return style == 1 && size == 0 ? 1 : 0
}
#endif

// MARK: - UIView.animate(springDuration:bounce:...)  (iOS 17)

extension UIView {
    public static func animate(springDuration duration: TimeInterval = 0.5, bounce: CGFloat = 0, initialSpringVelocity: CGFloat = 0,
                               delay: TimeInterval = 0, options: UIView.AnimationOptions = [],
                               animations: () -> Void, completion: ((Bool) -> Void)? = nil) {
        withoutActuallyEscaping(animations) { a in
            UIView.animate(withDuration: duration, delay: delay, usingSpringWithDamping: max(0.05, 1 - bounce),
                           initialSpringVelocity: initialSpringVelocity, options: options, animations: a, completion: completion)
        }
    }
}

// UIPopoverPresentationControllerSourceItem.frame(in:) (iOS 17)
extension UIPopoverPresentationControllerSourceItem {
    public func frame(in referenceView: UIView) -> CGRect? {
        if let v = self as? UIView { return v.convert(v.bounds, to: referenceView) }
        if let guide = self as? UILayoutGuide, let view = guide.owningView {
            return view.convert(guide.layoutFrame, to: referenceView)
        }
        if let item = self as? UIBarItem {
            let selector = NSSelectorFromString("view")
            let custom = (item as? UIBarButtonItem)?.customView
            let view = custom ?? (item.responds(to: selector) ? item.perform(selector)?.takeUnretainedValue() as? UIView : nil)
            if let view { return view.convert(view.bounds, to: referenceView) }
        }
        return nil
    }
}
