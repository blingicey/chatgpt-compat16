#if targetEnvironment(simulator)
import UIKit
import SwiftUI

private enum CoverKey: CCUITraitBridgedEnvironmentKey {
    static let defaultValue = -1
    static func read(from traits: UITraitCollection) -> Int { 0 }
    static func write(to traits: inout any CCUIMutableTraits, value: Int) {}
}

private enum CoverTxn: CCTransactionKey {
    static let defaultValue = false
}
private struct CoverValues: View {
    @Environment(\.self) var env
    let n: Int
    let input: CoverInput
    var body: some View {
        let passed = env[CoverKey.self] == n && env.appearsActive == (n != 1) &&
            env.overlayArrangementZIndex == n && env.splitArrangementAxis == Axis.horizontal &&
            env.navigationIndicatorVisibility == .hidden && env.allowedDynamicRange != nil &&
            env.listSectionSpacing != nil
        let _ = input.require(n, passed)
        let _ = env.backgroundProminence
        Text(verbatim: "\(n)").opacity(env.accessibilityPlayAnimatedImages ? 1 : 0.95)
    }
}

private struct CoverPlatform: UIViewRepresentable {
    let n: Int
    let input: CoverInput
    func makeUIView(context: Context) -> UILabel { UILabel() }
    func updateUIView(_ v: UILabel, context: Context) {
        let traits = v.traitCollection
        let valid = traits[CCUITraitDisplayScale.self] == traits.displayScale &&
            traits[CCUITraitUserInterfaceStyle.self] == traits.userInterfaceStyle &&
            traits[CCUITraitPreferredContentSizeCategory.self] == traits.preferredContentSizeCategory &&
            traits[CCUITraitUserInterfaceLevel.self] == traits.userInterfaceLevel &&
            traits[CCUITraitVerticalSizeClass.self] == traits.verticalSizeClass &&
            traits[CCUITraitHorizontalSizeClass.self] == traits.horizontalSizeClass &&
            traits[CCUITraitUserInterfaceIdiom.self] == traits.userInterfaceIdiom &&
            traits[CCUITraitAccessibilityContrast.self] == traits.accessibilityContrast &&
            traits[CCUITraitDisplayGamut.self] == traits.displayGamut &&
            traits[CCUITraitLayoutDirection.self] == traits.layoutDirection
        input.require(n, valid && Self.g16__layoutOptions(v).rawValue == 0)
        context.animate(changes: { v.tag = n; v.text = "A" })
    }
}

private struct CoverPlatformController: UIViewControllerRepresentable {
    let n: Int
    let input: CoverInput
    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }
    func updateUIViewController(_ vc: UIViewController, context: Context) {
        input.require(n, Self.g16__layoutOptions(vc).rawValue == 0)
        context.animate(changes: { vc.view.tag = n; vc.view.backgroundColor = .systemBlue })
    }
}

@inline(never) private func coverBorder(_ shape: Any) -> (any View)? { shape as? any View }
@MainActor private func coverBorderBody<V: View>(_ value: V) -> AnyView {
    AnyView(value.foregroundStyle(Color.blue).frame(width: 80, height: 44))
}
@MainActor private func coverBorderRoot(_ n: Int, _ p: CoverInput) -> AnyView {
    let value = coverBorder(g16ButtonBorder())
    p.require(n, value != nil)
    if let v = value { return coverBorderBody(v) }
    return AnyView(Text("A"))
}

@MainActor @_cdecl("cc_selftest_coverbridge")
public func cc_selftest_coverbridge() {
    coverRun("coverbridge", [
        CoverCase("platform") { n, p in CoverPlatform(n: n, input: p).frame(width: 90, height: 40) },
        CoverCase("controller") { n, p in CoverPlatformController(n: n, input: p).frame(width: 90, height: 40) },
        CoverCase("values") { n, p in
            CoverValues(n: n, input: p)
                .transformEnvironment(\.self) { v in
                    v[CoverKey.self] = n
                    v.appearsActive = n != 1
                    v.overlayArrangementZIndex = n
                    v.splitArrangementAxis = .horizontal
                    v.navigationIndicatorVisibility = .hidden
                    v.allowedDynamicRange = CCImageDynamicRange.standard
                    v.backgroundProminence = CCBackgroundProminence.increased
                    v.listSectionSpacing = CCListSectionSpacing.compact
                }
        },
        CoverCase("txn") { n, _ in
            Text(verbatim: "\(n)").modifier(CC_ValueTransactionModifier(value: n) { t in
                t[CoverTxn.self] = !t[CoverTxn.self]
            })
        },
        CoverCase("placeholder") { n, _ in
            Text(verbatim: "\(n)").foregroundStyle(CCPlaceholderTextShapeStyle())
        },
        CoverCase("borderShape") { n, p in coverBorderRoot(n,p) },
        CoverCase("menu") { n, _ in
            Menu("A") { Button("B") {} }.g16_menuActionDismissBehavior(n == 1 ? .enabled : .disabled)
        },
        CoverCase("spacing") { n, _ in
            List {
                CCSection(header: Text("A")) { Text(verbatim: "\(n)") }
            }.listSectionSpacing(CCListSectionSpacing.custom(CGFloat(n + 4)))
        },
        CoverCase("groupSections") { n, _ in
            Group(sections: TupleView((CCSection(header: Text("A")) { Text(verbatim: "\(n)") },
                                       CCSection(header: Text("B")) { Text("C") }))) { (groups: CCSectionCollection) in
                VStack { ForEach(groups) { section in VStack { section.header; section.content } } }
            }
        }
    ])
}
#endif
