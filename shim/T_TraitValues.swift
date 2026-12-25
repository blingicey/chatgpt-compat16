#if targetEnvironment(simulator)
import UIKit

private enum CCTestCountTrait: CCUITraitDefinition {
    static let defaultValue = 0
}

@MainActor @_cdecl("cc_selftest_traitvalues")
public func cc_selftest_traitvalues() {
    let log = CCRoundLog("traitvalues")
    // System values originate in UIKit itself, not the shim's custom table.
    let base = UITraitCollection(traitsFrom: [
        UITraitCollection(preferredContentSizeCategory: .extraExtraLarge),
        UITraitCollection(userInterfaceStyle: .dark)
    ])
    let source = base.modifyingTraits { (m: inout any CCUIMutableTraits) in
        m.displayScale = 2
        m[CCTestCountTrait.self] = 41
    }
    log.check(source.preferredContentSizeCategory == .extraExtraLarge &&
              source.userInterfaceStyle == .dark && source[CCTestCountTrait.self] == 41,
              "source", "original traits", "value=\(source[CCTestCountTrait.self])")
    let copy = source.modifyingTraits { (m: inout any CCUIMutableTraits) in
        log.check(m.preferredContentSizeCategory == .extraExtraLarge, "size", "XXL",
                  m.preferredContentSizeCategory.rawValue)
        log.check(m.userInterfaceStyle == .dark, "style", "dark", "\(m.userInterfaceStyle.rawValue)")
        log.check(m[CCTestCountTrait.self] == 41, "custom", "41", "\(m[CCTestCountTrait.self])")
        m[CCTestCountTrait.self] += 1
        m.userInterfaceStyle = .light
    }
    log.check(copy[CCTestCountTrait.self] == 42 && copy.userInterfaceStyle == .light &&
              copy.preferredContentSizeCategory == .extraExtraLarge, "copy", "42, light, XXL",
              "value=\(copy[CCTestCountTrait.self]) style=\(copy.userInterfaceStyle.rawValue)")
    log.check(source[CCTestCountTrait.self] == 41 && source.userInterfaceStyle == .dark,
              "immutable", "41, dark", "value=\(source[CCTestCountTrait.self])")

    let view = UIView()
    let controller = UIViewController()
    view.overrideUserInterfaceStyle = .dark
    controller.overrideUserInterfaceStyle = .light
    var overrides = CCUITraitOverrides()
    overrides[CCTestCountTrait.self] = 5
    view.traitOverrides = overrides
    controller.traitOverrides = overrides
    log.check(view.overrideUserInterfaceStyle == .dark, "view", "keep dark",
              "\(view.overrideUserInterfaceStyle.rawValue)")
    log.check(controller.overrideUserInterfaceStyle == .light, "controller", "keep light",
              "\(controller.overrideUserInterfaceStyle.rawValue)")
    overrides.userInterfaceStyle = .light
    view.traitOverrides = overrides
    overrides.userInterfaceStyle = .dark
    controller.traitOverrides = overrides
    log.check(view.overrideUserInterfaceStyle == .light && controller.overrideUserInterfaceStyle == .dark,
              "override", "light, dark", "\(view.overrideUserInterfaceStyle.rawValue),\(controller.overrideUserInterfaceStyle.rawValue)")
    overrides.remove(CCUITraitUserInterfaceStyle.self)
    view.traitOverrides = overrides
    controller.traitOverrides = overrides
    log.check(view.overrideUserInterfaceStyle == .unspecified && controller.overrideUserInterfaceStyle == .unspecified,
              "remove", "both unspecified", "\(view.overrideUserInterfaceStyle.rawValue),\(controller.overrideUserInterfaceStyle.rawValue)")
    log.done()
}
#endif
