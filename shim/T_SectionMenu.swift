#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCSectionMenuState: ObservableObject {
    @Published var flag = true
}

// Menu content in two shapes. The flag replaces one branch with the other while mounted.
@ViewBuilder private func ccSectionMenuShapes(_ flag: Bool) -> some View {
    if flag {
        CCSection(header: Text("A")) { Button { } label: { Label("one", systemImage: "star") } }
    } else {
        TupleView((
            Optional(CCSection { Button { } label: { Label("two", systemImage: "star") } }),
            CCSection(header: Text("B")) {
                TupleView((Button("three") { },
                           Optional(TupleView((Divider(),
                                               Button { } label: { Label("four", systemImage: "trash") })))))
            }))
    }
}

private struct CCSectionMenuScreen: View {
    @ObservedObject var state: CCSectionMenuState
    let kind: Int
    var body: some View {
        switch kind {
        case 0:
            NavigationStack {
                Text("toolbar").toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu { ccSectionMenuShapes(state.flag) } label: { Image(systemName: "ellipsis") }
                    }
                }
            }
        case 1:
            Menu { ccSectionMenuShapes(state.flag) } label: { Text("menu") }
        case 2:
            Text("context").contextMenu { ccSectionMenuShapes(state.flag) }
        default:
            List { ccSectionMenuShapes(state.flag) }
        }
    }
}

// Menu elements reachable through public UIKit properties of the mounted views.
private struct CCMenuTally {
    var buttons = 0, menus = 0, inline = 0, actions = 0, deferred = 0, interactions = 0, configs = 0

    @MainActor mutating func add(_ menu: UIMenu) {
        menus += 1
        if menu.options.contains(.displayInline) { inline += 1 }
        for child in menu.children {
            if let sub = child as? UIMenu { add(sub) }
            else if child is UIDeferredMenuElement { deferred += 1 }
            else { actions += 1 }
        }
    }
    // With build set, each context menu interaction's delegate is also asked for its configuration.
    @MainActor mutating func scan(_ view: UIView, build: Bool) {
        if let button = view as? UIButton, let menu = button.menu { buttons += 1; add(menu) }
        if let bar = view as? UINavigationBar {
            for item in bar.items ?? [] {
                for entry in (item.leftBarButtonItems ?? []) + (item.rightBarButtonItems ?? []) {
                    if let menu = entry.menu { buttons += 1; add(menu) }
                }
            }
        }
        for case let interaction as UIContextMenuInteraction in view.interactions {
            interactions += 1
            let point = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            if build, interaction.delegate?.contextMenuInteraction(interaction, configurationForMenuAtLocation: point) != nil {
                configs += 1
            }
        }
        for child in view.subviews { scan(child, build: build) }
    }
    @MainActor static func of(_ view: UIView, build: Bool) -> CCMenuTally {
        var tally = CCMenuTally()
        tally.scan(view, build: build)
        return tally
    }
    var text: String {
        "buttons=\(buttons) menus=\(menus) inline=\(inline) actions=\(actions) deferred=\(deferred) interactions=\(interactions)"
    }
}

@MainActor private final class CCSectionMenuMount {
    var window: UIWindow?
    weak var host: UIViewController?
}

// One container per window: mount, lay out, flip, then remove the window so its host and graphs go away.
@MainActor private func ccSectionMenuRun(_ kind: Int, _ log: CCRoundLog) {
    let names = ["toolbar", "menu", "contextMenu", "list"]
    guard kind < names.count else { log.done(); return }
    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
        log.check(false, "scene", "UIWindowScene", "none")
        log.done()
        return
    }
    let name = names[kind], state = CCSectionMenuState(), mount = CCSectionMenuMount()
    let w = UIWindow(windowScene: scene)
    w.windowLevel = UIWindow.Level(rawValue: -10)
    let host = UIHostingController(rootView: CCSectionMenuScreen(state: state, kind: kind))
    w.rootViewController = host
    w.isHidden = false
    mount.window = w
    mount.host = host
    log.trace("\(name) mounted")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        guard let w = mount.window else { return }
        w.layoutIfNeeded()
        let before = CCMenuTally.of(w, build: false)
        log.trace("\(name) flip \(before.text)")
        state.flag = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard let w = mount.window else { return }
            w.layoutIfNeeded()
            let after = CCMenuTally.of(w, build: false)
            log.trace("\(name) configurations \(after.text)")
            let built = CCMenuTally.of(w, build: true)
            log.trace("\(name) teardown configs=\(built.configs)")
            w.isHidden = true
            w.rootViewController = nil
            w.windowScene = nil
            mount.window = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                log.check(true, name, "survives mount, flip and teardown",
                          "before{\(before.text)} after{\(after.text)} configs=\(built.configs) hostFreed=\(mount.host == nil)")
                ccSectionMenuRun(kind + 1, log)
            }
        }
    }
}

@MainActor @_cdecl("cc_selftest_sectionmenu")
public func cc_selftest_sectionmenu() {
    ccSectionMenuRun(0, CCRoundLog("sectionmenu"))
}
#endif
