import UIKit

#if targetEnvironment(simulator)
// The chat screen builds a trait collection in viewDidLoad: it reads every
// system trait of an existing collection, the iOS 17 ones included, and
// writes them into UITraitCollection(mutations:). The device stopped inside
// that closure once; what follows it had never run anywhere.
@MainActor @_cdecl("cc_selftest_traits")
public func cc_selftest_traits() {
    let log = CCRoundLog("traits")
    let source = UITraitCollection(traitsFrom: [
        UITraitCollection(userInterfaceStyle: .dark), UITraitCollection(userInterfaceIdiom: .phone),
        UITraitCollection(layoutDirection: .rightToLeft), UITraitCollection(displayScale: 3),
        UITraitCollection(horizontalSizeClass: .regular), UITraitCollection(verticalSizeClass: .compact),
        UITraitCollection(preferredContentSizeCategory: .accessibilityLarge), UITraitCollection(displayGamut: .P3),
        UITraitCollection(accessibilityContrast: .high), UITraitCollection(userInterfaceLevel: .elevated),
        UITraitCollection(legibilityWeight: .bold)])
    var newer: [String] = []
    for name in ["imageDynamicRange", "activeAppearance", "sceneCaptureState", "listEnvironment", "toolbarItemPresentationSize", "typesettingLanguage"] {
        if !source.responds(to: NSSelectorFromString(name)) { newer.append(name) }
    }
    log.check(newer.isEmpty, "newer", "iOS 17 trait getters answer", "missing=\(newer)")
    _ = source.value(forKey: "imageDynamicRange")
    _ = source.value(forKey: "activeAppearance")
    let copy: (inout any CCUIMutableTraits) -> Void = { m in
        m.userInterfaceStyle = source.userInterfaceStyle
        m.userInterfaceLevel = source.userInterfaceLevel
        m.accessibilityContrast = source.accessibilityContrast
        m.displayGamut = source.displayGamut
        m.displayScale = source.displayScale
        m.userInterfaceIdiom = source.userInterfaceIdiom
        m.horizontalSizeClass = source.horizontalSizeClass
        m.verticalSizeClass = source.verticalSizeClass
        m.layoutDirection = source.layoutDirection
        m.preferredContentSizeCategory = source.preferredContentSizeCategory
        m.legibilityWeight = source.legibilityWeight
    }
    let built = UITraitCollection(mutations: copy)
    func same(_ t: UITraitCollection) -> [String] {
        var bad: [String] = []
        if t.userInterfaceIdiom != .phone { bad.append("idiom") }
        if t.layoutDirection != .rightToLeft { bad.append("direction") }
        if t.displayScale != 3 { bad.append("scale") }
        if t.horizontalSizeClass != .regular { bad.append("horizontal") }
        if t.verticalSizeClass != .compact { bad.append("vertical") }
        if t.preferredContentSizeCategory != .accessibilityLarge { bad.append("category") }
        if t.displayGamut != .P3 { bad.append("gamut") }
        if t.accessibilityContrast != .high { bad.append("contrast") }
        if t.userInterfaceLevel != .elevated { bad.append("level") }
        if t.legibilityWeight != .bold { bad.append("weight") }
        return bad
    }
    log.check(built.userInterfaceStyle == .dark && same(built).isEmpty, "built", "every copied trait is kept",
              "style=\(built.userInterfaceStyle.rawValue) wrong=\(same(built))")
    let light: (inout any CCUIMutableTraits) -> Void = { $0.userInterfaceStyle = .light }
    let changed = built.modifyingTraits(light)
    log.check(changed.userInterfaceStyle == .light && same(changed).isEmpty && built.userInterfaceStyle == .dark,
              "modified", "one trait changed, the rest and the original kept",
              "style=\(changed.userInterfaceStyle.rawValue) wrong=\(same(changed)) original=\(built.userInterfaceStyle.rawValue)")
    let empty: (inout any CCUIMutableTraits) -> Void = { _ in }
    let plain = UITraitCollection(mutations: empty)
    log.check(plain.userInterfaceStyle == .unspecified && plain.displayScale == 0, "empty", "no trait set",
              "style=\(plain.userInterfaceStyle.rawValue) scale=\(plain.displayScale)")
    let view = UIView()
    var overrides = view.traitOverrides
    overrides.userInterfaceStyle = .dark
    view.traitOverrides = overrides
    log.check(view.overrideUserInterfaceStyle == .dark && view.traitOverrides.userInterfaceStyle == .dark,
              "override", "view override reaches UIKit", "style=\(view.overrideUserInterfaceStyle.rawValue)")
    log.done()
}
#endif
