#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// A second navigation stack in the same scene must not receive a queued
// activation or a binding write from the first one.
private final class CCFindModel: ObservableObject {
    @Published var open = false
    @Published var query = ""
    var writes: [Bool] = []
}

private final class CCFindRoute: ObservableObject {
    @Published var model = CCFindModel()
    @Published var detail = false
    @Published var sheet = false
    @Published var policy = 0
}

private struct CCFindDirectory: View {
    @ObservedObject var model: CCFindModel
    var body: some View {
        Color.teal.navigationTitle("Files")
            .searchable(text: $model.query, isPresented: Binding(get: { model.open }, set: {
                model.writes.append($0)
                model.open = $0
            }), placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Find"))
    }
}

private struct CCFindInfo: View {
    @ObservedObject var route: CCFindRoute
    var body: some View {
        let custom = route.policy == 2
        let restore = route.policy == 1
        let stop: PresentationDetent = custom ? .height(188) : .medium
        ScrollView { Color.blue.frame(height: 1200) }
            .presentationDetents([stop, .large])
            .g16_presentationContentInteraction(restore ? .resizes : .scrolls)
            .g16_presentationBackgroundInteraction(restore ? .disabled : .enabled(upThrough: stop))
            .g16_presentationCornerRadius(restore ? nil : 17)
    }
}

private struct CCFindStack: View {
    @ObservedObject var route: CCFindRoute
    var body: some View {
        NavigationStack {
            CCFindDirectory(model: route.model)
                .navigationDestination(isPresented: $route.detail) { Text("Details") }
        }
        .sheet(isPresented: $route.sheet) { CCFindInfo(route: route) }
    }
}

@MainActor @_cdecl("cc_selftest_search16")
public func cc_selftest_search16() {
    let log = CCRoundLog("search16", afterHost: true, timeout: 40)
    let a = CCFindRoute(), b = CCFindRoute()
    let old = a.model
    _ = log.host(CCFindStack(route: a), staged: true) { w in
        guard let scene = w.windowScene else {
            log.check(false, "scene", "attached window", "detached")
            log.done()
            return
        }
        let other = UIWindow(windowScene: scene)
        other.windowLevel = UIWindow.Level(rawValue: -11)
        other.rootViewController = UIHostingController(rootView: CCFindStack(route: b))
        other.isHidden = false
        let prior = scene.windows.first(where: { $0.isKeyWindow })
        @MainActor func stack(_ root: UIViewController?) -> UINavigationController? {
            guard let root else { return nil }
            if let nav = root as? UINavigationController { return nav }
            for child in root.children {
                if let nav = stack(child) { return nav }
            }
            return nil
        }
        @MainActor func controller(_ window: UIWindow) -> UISearchController? {
            stack(window.rootViewController)?.viewControllers.first?.navigationItem.searchController
        }
        @MainActor func check(_ id: String, _ left: Bool, _ right: Bool) {
            let l = controller(w)?.isActive, r = controller(other)?.isActive
            log.check(l == left && r == right && a.model.open == left && b.model.open == right,
                      id, "active and binding \(left)/\(right)",
                      "active=\(String(describing: l))/\(String(describing: r)) binding=\(a.model.open)/\(b.model.open)")
        }
        @MainActor func sheet() -> UISheetPresentationController? {
            w.rootViewController?.presentedViewController?.sheetPresentationController
        }
        @MainActor func policy(_ id: String, _ mode: Int) {
            guard let s = sheet() else {
                log.check(false, id, "sheet", "missing")
                return
            }
            let ids = s.detents.map(\.identifier)
            let stop = ids.first { $0 != .large }
            let upTo = s.largestUndimmedDetentIdentifier
            let expand = s.prefersScrollingExpandsWhenScrolledToEdge
            let radius = s.preferredCornerRadius
            let reset = mode == 1
            log.check(ids.count == 2 && ids.contains(.large) && stop != nil &&
                      (mode == 2 ? stop != .medium : stop == .medium), id + "Stops",
                      "two detents, custom=\(mode == 2)", "count=\(ids.count) medium=\(stop == .medium)")
            log.check(expand == reset, id + "Expand", "expand=\(reset)", "expand=\(expand)")
            log.check(reset ? upTo == nil : (stop != nil && upTo == stop), id + "Undim",
                      reset ? "disabled" : "through first stop", "nil=\(upTo == nil) matches=\(upTo == stop)")
            log.check(reset ? radius == nil : radius == 17, id + "Corner",
                      reset ? "system" : "17", "radius=\(String(describing: radius))")
            log.check(!s.presentedViewController.isModalInPresentation, id + "Dismissible",
                      "interactive dismissal permitted", "locked=\(s.presentedViewController.isModalInPresentation)")
        }
        var first: UISheetPresentationController?
        log.afterInitialLayout(in: w) {
            ccReadSteps([
                (0.8, {
                    check("initial", false, false)
                    other.makeKey()
                    b.model.open = true
                }),
                (0.9, {
                    check("right", false, true)
                    b.model.open = false
                }),
                (0.8, {
                    check("closed", false, false)
                    w.makeKey()
                    a.detail = true
                }),
                (0.9, {
                    let depth = stack(w.rootViewController)?.viewControllers.count
                    log.check(depth == 2, "push", "depth=2", "depth=\(depth ?? 0)")
                    a.model.open = true
                }),
                (0.5, {
                    log.check(controller(w)?.isActive != true && controller(other)?.isActive == false,
                              "offscreen", "no hidden search", "left=\(controller(w)?.isActive == true)")
                    a.model.open = false
                    a.detail = false
                }),
                (0.9, {
                    check("pop", false, false)
                    a.model = CCFindModel()
                    a.model.open = true
                }),
                (0.9, {
                    check("replace", true, false)
                    controller(w)?.isActive = false
                }),
                (0.9, {
                    check("cancel", false, false)
                    log.check(old.writes.isEmpty && a.model.writes == [false] && b.model.writes.isEmpty,
                              "owner", "one write to replacement",
                              "old=\(old.writes) new=\(a.model.writes) other=\(b.model.writes)")
                    a.model.open = false
                    a.sheet = true
                }),
                (1.0, {
                    first = sheet()
                    policy("medium", 0)
                    a.policy = 1
                }),
                (0.6, {
                    policy("reset", 1)
                    log.check(first != nil && first === sheet(), "sameSheet", "unchanged controller", "same=\(first === sheet())")
                    a.sheet = false
                }),
                (0.9, {
                    log.check(w.rootViewController?.presentedViewController == nil, "dismiss", "dismissed", "sheet=\(sheet() != nil)")
                    a.policy = 2
                    a.sheet = true
                }),
                (1.0, {
                    policy("custom", 2)
                    a.sheet = false
                }),
                (0.9, {
                    check("return", false, false)
                    prior?.makeKey()
                    other.isHidden = true
                    other.rootViewController = nil
                    log.done()
                })
            ])
        }
    }
}
#endif
