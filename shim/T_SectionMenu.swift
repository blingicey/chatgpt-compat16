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

// Menu elements reachable through public UIKit properties of the mounted views,
// plus those returned by a configuration's action provider.
private struct CCMenuTally {
    var buttons = 0, menus = 0, inline = 0, actions = 0, deferred = 0, configs = 0, provided = 0

    @MainActor mutating func add(_ menu: UIMenu) {
        menus += 1
        if menu.options.contains(.displayInline) { inline += 1 }
        for child in menu.children {
            if let sub = child as? UIMenu { add(sub) }
            else if child is UIDeferredMenuElement { deferred += 1 }
            else { actions += 1 }
        }
    }
    @MainActor mutating func scan(_ view: UIView) {
        if let button = view as? UIButton, let menu = button.menu { buttons += 1; add(menu) }
        if let bar = view as? UINavigationBar {
            for item in bar.items ?? [] {
                for entry in (item.leftBarButtonItems ?? []) + (item.rightBarButtonItems ?? []) {
                    if let menu = entry.menu { buttons += 1; add(menu) }
                }
            }
        }
        for child in view.subviews { scan(child) }
    }
    var text: String {
        "buttons=\(buttons) menus=\(menus) inline=\(inline) actions=\(actions) deferred=\(deferred) configs=\(configs) provided=\(provided)"
    }
}

// Views of a presented menu: anything whose class name contains "ContextMenu", and what sits inside it.
private struct CCMenuViews {
    var views = 0, cells = 0, sections = 0, items = 0
    var labels: [String] = []

    @MainActor mutating func scan(_ view: UIView, inside: Bool) {
        let name = NSStringFromClass(type(of: view))
        let own = name.contains("ContextMenu")
        if own {
            views += 1
            if name.contains("Cell") { cells += 1 }
        }
        let within = inside || own
        if within {
            if let label = view as? UILabel, let title = label.text, !title.isEmpty, labels.count < 12 {
                labels.append(title)
            }
            if let list = view as? UICollectionView {
                let count = list.numberOfSections
                sections += count
                for section in 0..<count { items += list.numberOfItems(inSection: section) }
            }
        }
        for child in view.subviews { scan(child, inside: within) }
    }
    @MainActor static func of(_ scene: UIWindowScene) -> CCMenuViews {
        var found = CCMenuViews()
        for window in scene.windows { found.scan(window, inside: false) }
        return found
    }
    var text: String {
        "views=\(views) cells=\(cells) sections=\(sections) items=\(items) labels=\(labels.joined(separator: "|"))"
    }
}

// The text sits in the middle of the safe area. On a phone with a Dynamic Island that is not the middle of the screen.
@MainActor private func ccMenuPoint(_ view: UIView) -> CGPoint {
    let area = view.bounds.inset(by: view.safeAreaInsets)
    return CGPoint(x: area.midX, y: area.midY)
}

@MainActor private func ccSectionMenuInteractions(_ view: UIView, _ out: inout [UIContextMenuInteraction]) {
    if let button = view as? UIButton, let own = button.contextMenuInteraction,
       !out.contains(where: { $0 === own }) {
        out.append(own)
    }
    for case let interaction as UIContextMenuInteraction in view.interactions {
        if !out.contains(where: { $0 === interaction }) { out.append(interaction) }
    }
    for child in view.subviews { ccSectionMenuInteractions(child, &out) }
}

// One container per window: mount as key window, present and dismiss the menu, flip, present and
// dismiss again, then remove the window so its host and graphs go away.
@MainActor private final class CCSectionMenuRunner {
    private let kind: Int
    private let name: String
    private let scene: UIWindowScene
    private let log: CCRoundLog
    private let next: @MainActor () -> Void
    private let state = CCSectionMenuState()
    private var window: UIWindow?
    private weak var host: UIViewController?
    private weak var previousKey: UIWindow?
    private var presented = [false, false]
    private var shown = [CCMenuViews(), CCMenuViews()]
    private var mounted = [CCMenuTally(), CCMenuTally()]
    private var provided = [CCMenuTally(), CCMenuTally()]
    private var route = ["none", "none"]
    private var hasMenus: Bool { kind < 3 }

    init(_ kind: Int, _ name: String, _ scene: UIWindowScene, _ log: CCRoundLog,
         next: @escaping @MainActor () -> Void) {
        self.kind = kind
        self.name = name
        self.scene = scene
        self.log = log
        self.next = next
    }

    private func after(_ seconds: Double, _ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { body() }
    }
    private func interactions() -> [UIContextMenuInteraction] {
        var found: [UIContextMenuInteraction] = []
        if let w = window { ccSectionMenuInteractions(w, &found) }
        return found
    }

    func start() {
        previousKey = scene.windows.first(where: { $0.isKeyWindow })
        let w = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: CCSectionMenuScreen(state: state, kind: kind))
        w.rootViewController = controller
        window = w
        host = controller
        if hasMenus {
            // A menu is presented only from a visible key window.
            w.windowLevel = .normal
            w.makeKeyAndVisible()
        } else {
            w.windowLevel = UIWindow.Level(rawValue: -10)
            w.isHidden = false
        }
        log.trace("\(name) mounted key=\(w.isKeyWindow)")
        if hasMenus {
            after(0.4) { self.attempt(0, 0) }
        } else {
            after(0.2) {
                self.window?.layoutIfNeeded()
                self.log.trace("\(self.name) flip")
                self.state.flag = false
                self.after(0.2) {
                    self.window?.layoutIfNeeded()
                    self.teardown()
                }
            }
        }
    }

    // Presents the menu of one interaction. With nothing on screen afterwards, the next interaction is tried.
    private func attempt(_ phase: Int, _ index: Int) {
        guard let w = window else { return }
        w.layoutIfNeeded()
        let found = interactions()
        guard index < min(found.count, 3) else {
            log.trace("\(name) phase\(phase) nothing presented interactions=\(found.count)")
            provide(phase)
            return
        }
        let interaction = found[index]
        guard let view = interaction.view else {
            attempt(phase, index + 1)
            return
        }
        let selector = NSSelectorFromString("_presentMenuAtLocation:")
        guard interaction.responds(to: selector), let imp = interaction.method(for: selector) else {
            log.trace("\(name) phase\(phase) _presentMenuAtLocation: missing")
            provide(phase)
            return
        }
        let base = CCMenuViews.of(scene).views
        let point = ccMenuPoint(view)
        let kindOfView = view is UIButton ? "button" : "view"
        log.trace("\(name) phase\(phase) present #\(index)/\(found.count) \(kindOfView)=\(NSStringFromClass(type(of: view))) size=\(Int(view.bounds.width))x\(Int(view.bounds.height)) key=\(w.isKeyWindow)")
        typealias Present = @convention(c) (AnyObject, Selector, CGPoint) -> Void
        unsafeBitCast(imp, to: Present.self)(interaction, selector, point)
        log.trace("\(name) phase\(phase) present returned")
        after(0.5) {
            let views = CCMenuViews.of(self.scene)
            var tally = CCMenuTally()
            if let w = self.window { tally.scan(w) }
            var visible = false
            let visibleKey = "_hasVisibleMenu"
            if interaction.responds(to: NSSelectorFromString(visibleKey)),
               let value = interaction.value(forKey: visibleKey) as? Bool {
                visible = value
            }
            let ok = views.views > base || visible
            self.log.trace("\(self.name) phase\(phase) dismiss #\(index) shown=\(ok) visible=\(visible) base=\(base) \(views.text) \(tally.text)")
            if ok {
                self.presented[phase] = true
                self.shown[phase] = views
                self.mounted[phase] = tally
                self.route[phase] = "\(kindOfView)#\(index)"
            }
            interaction.dismissMenu()
            self.log.trace("\(self.name) phase\(phase) dismissed")
            self.after(0.35) {
                if ok { self.provide(phase) } else { self.attempt(phase, index + 1) }
            }
        }
    }

    // Asks each interaction's delegate for its configuration and calls the configuration's action provider.
    private func provide(_ phase: Int) {
        guard let w = window else { return }
        var tally = CCMenuTally()
        if !presented[phase] {
            var current = CCMenuTally()
            current.scan(w)
            mounted[phase] = current
        }
        let key = "actionProvider"
        for (index, interaction) in interactions().prefix(3).enumerated() {
            guard let view = interaction.view, let delegate = interaction.delegate else { continue }
            let point = ccMenuPoint(view)
            log.trace("\(name) phase\(phase) configuration #\(index)")
            guard let config = delegate.contextMenuInteraction(interaction, configurationForMenuAtLocation: point) else { continue }
            tally.configs += 1
            guard config.responds(to: NSSelectorFromString(key)), let raw = config.value(forKey: key) else { continue }
            log.trace("\(name) phase\(phase) actionProvider #\(index)")
            typealias Provider = @convention(block) ([UIMenuElement]) -> UIMenu?
            let provider = unsafeBitCast(raw as AnyObject, to: Provider.self)
            if let menu = provider([]) {
                tally.provided += 1
                tally.add(menu)
            }
        }
        provided[phase] = tally
        log.trace("\(name) phase\(phase) provided \(tally.text)")
        if phase == 0 {
            log.trace("\(name) flip")
            state.flag = false
            after(0.3) { self.attempt(1, 0) }
        } else {
            after(0.1) { self.teardown() }
        }
    }

    private func built(_ phase: Int) -> Bool {
        presented[phase] || provided[phase].actions > 0 || mounted[phase].actions > 0
    }

    private func teardown() {
        guard let w = window else { return }
        log.trace("\(name) teardown")
        w.isHidden = true
        w.rootViewController = nil
        w.windowScene = nil
        window = nil
        if hasMenus { previousKey?.makeKey() }
        log.trace("\(name) removed")
        after(0.3) {
            let freed = self.host == nil
            guard self.hasMenus else {
                self.log.check(true, self.name, "survives mount, flip and teardown", "no menu, hostFreed=\(freed)")
                self.next()
                return
            }
            let count = (self.built(0) ? 1 : 0) + (self.built(1) ? 1 : 0)
            let presents = (self.presented[0] ? 1 : 0) + (self.presented[1] ? 1 : 0)
            var detail = "presentations=\(presents)/2 built=\(count)/2 hostFreed=\(freed)"
            for phase in 0..<2 {
                detail += " flag\(phase == 0 ? "A" : "B"){route=\(self.route[phase]) \(self.shown[phase].text) mounted{\(self.mounted[phase].text)} provider{\(self.provided[phase].text)}}"
            }
            if count > 0 {
                self.log.check(true, self.name, "menu content built, flipped and torn down", detail)
            } else {
                self.log.check(false, "\(self.name) not built", "menu content built at least once", detail)
            }
            self.next()
        }
    }
}

@MainActor private func ccSectionMenuRun(_ kind: Int, _ scene: UIWindowScene, _ log: CCRoundLog) {
    let names = ["toolbar", "menu", "contextMenu", "list"]
    guard kind < names.count else { log.done(); return }
    CCSectionMenuRunner(kind, names[kind], scene, log, next: { ccSectionMenuRun(kind + 1, scene, log) }).start()
}

@MainActor @_cdecl("cc_selftest_sectionmenu")
public func cc_selftest_sectionmenu() {
    // afterHost with no call to host(): CCRoundLog's 7.7 s deadline is not armed. This test has its own.
    let log = CCRoundLog("sectionmenu", afterHost: true)
    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
        log.check(false, "scene", "UIWindowScene", "none")
        log.done()
        return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 24) {
        log.check(false, "deadline", "finished checks before 24 s", "still running")
        log.done()
    }
    ccSectionMenuRun(0, scene, log)
}
#endif
