import SwiftUI
import UIKit

#if targetEnvironment(simulator)
// Device, build s11: the Codex home list died in `swift_release` while its view value was destroyed. The
// application called iOS 16's own `View.listSectionSpacing(_:)`, which does not return the two modifiers the
// iOS 17 declaration promises, and then treated the result as those two modifiers.
@MainActor @_cdecl("cc_selftest_listspacing")
public func cc_selftest_listspacing() {
    let log = CCRoundLog("listspacing")
    let name = "$s7SwiftUI4ViewPAAE18listSectionSpacingyQrAA04ListeF0VF"
    var own = Dl_info(), found = Dl_info()
    _ = dladdr(#dsohandle, &own)
    let image = own.dli_fname.flatMap { dlopen($0, RTLD_NOLOAD | RTLD_LAZY) }
    let symbol = image.flatMap { dlsym($0, name) }
    if let symbol { _ = dladdr(symbol, &found) }
    let ours = own.dli_fname.map { String(cString: $0) } ?? "?", theirs = found.dli_fname.map { String(cString: $0) } ?? "none"
    log.check(symbol != nil && ours == theirs, "export", "the system name is answered by this library", "found in \(theirs)")

    typealias Expected<V: View> = ModifiedContent<ModifiedContent<V, _TraitWritingModifier<CCListSectionSpacingTraitKey>>,
                                                 _EnvironmentKeyWritingModifier<CCListSectionSpacing?>>
    func shape<V: View>(_ base: V, _ spacing: CCListSectionSpacing) -> (Bool, String, Int) {
        let made = base.listSectionSpacing(spacing)
        return (type(of: made) == Expected<V>.self, String(reflecting: type(of: made)), MemoryLayout.size(ofValue: made))
    }
    let list = List { Text("a"); Text("b") }.listStyle(.plain)
    let a = shape(Color.red, .custom(0)), b = shape(list, .compact), c = shape(Text("x"), .default)
    log.check(a.0 && b.0 && c.0, "type", "result is trait modifier then environment modifier", "\(a.1) | \(b.1) | \(c.1)")
    let unit = MemoryLayout<Expected<EmptyView>>.size
    log.check(unit == 16 + 18 && MemoryLayout<_EnvironmentKeyWritingModifier<CCListSectionSpacing?>>.size == 18,
              "layout", "trait value, then key path and value", "size=\(unit)")

    // The reference word must be a real key path in every copy: read it back through a mirror, then build,
    // lay out, rebuild and drop hosted lists so the value is copied and destroyed by the graph.
    let made = Color.red.listSectionSpacing(.custom(4)) as Any
    let modifier = Mirror(reflecting: made).children.first { $0.label == "modifier" }?.value
    let key = modifier.flatMap { Mirror(reflecting: $0).children.first { $0.label == "keyPath" }?.value }
    log.check(key is WritableKeyPath<EnvironmentValues, CCListSectionSpacing?>, "keypath", "key path word is set",
              "\(key.map { String(reflecting: type(of: $0)) } ?? "nil")")
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
    var rounds = 0
    for i in 0..<6 {
        let spacing: CCListSectionSpacing = i % 2 == 0 ? .custom(CGFloat(i)) : .compact
        let root = List { ForEach(0..<(3 + i), id: \.self) { Text("row \($0)") } }
            .listStyle(.plain).listSectionSpacing(spacing).tint(Color.blue)
        let host = UIHostingController(rootView: root)
        window.rootViewController = host
        window.isHidden = false
        host.view.setNeedsLayout(); host.view.layoutIfNeeded()
        host.rootView = root
        host.view.layoutIfNeeded()
        rounds += 1
    }
    window.rootViewController = nil
    window.isHidden = true
    log.check(rounds == 6, "host", "six lists built and destroyed", "rounds=\(rounds)")
    log.done()
}
#endif
