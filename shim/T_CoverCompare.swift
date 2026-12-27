#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// iOS 16 has searchable(text:...) and a native controller but no SwiftUI
// isPresented: overload. Run the same push / pop / replace sequence twice.
// Control activation is direct on UISearchController, never a simulated edit.
private final class CoverQuery: ObservableObject {
    @Published var open = false
    @Published var text = ""
}
private final class CoverListState: ObservableObject {
    @Published var current = CoverQuery()
    @Published var detail = false
}

private struct CoverListChild: View {
    @ObservedObject var query: CoverQuery
    let native: Bool
    var body: some View {
        if native {
            Color.blue.navigationTitle("A")
                .searchable(text: $query.text, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("B"))
        } else {
            Color.blue.navigationTitle("A")
                .searchable(text: $query.text, isPresented: $query.open,
                            placement: .navigationBarDrawer(displayMode: .always), prompt: Text("B"))
        }
    }
}
private struct CoverListRoot: View {
    @ObservedObject var state: CoverListState
    let native: Bool
    var body: some View {
        NavigationStack {
            CoverListChild(query: state.current, native: native)
                .navigationDestination(isPresented: $state.detail) { Text("C") }
        }
    }
}

@MainActor private func coverCompareList(_ native: Bool) {
    let name = native ? "covernative" : "coverfind"
    let log = CCRoundLog(name, afterHost: true, timeout: 45)
    let state = CoverListState()
    _ = log.host(CoverListRoot(state: state, native: native), staged: true) { window in
        let prior = window.windowScene?.windows.first(where: { $0.isKeyWindow })
        window.makeKeyAndVisible()
        @MainActor func nav(_ root: UIViewController?) -> UINavigationController? {
            guard let root else { return nil }
            if let stack = root as? UINavigationController { return stack }
            for child in root.children {
                if let result = nav(child) { return result }
            }
            return nil
        }
        @MainActor func controller() -> UISearchController? {
            nav(window.rootViewController)?.viewControllers.first?.navigationItem.searchController
        }
        @MainActor func check(_ id: String, _ open: Bool, depth: Int = 1) {
            let c = controller()
            let actual = nav(window.rootViewController)?.viewControllers.count
            let bound = state.current.open
            let detail = "depth=\(actual ?? 0) key=\(window.isKeyWindow) controller=\(c != nil) active=\(c?.isActive == true) binding=\(bound)"
            log.check(c?.isActive == open && actual == depth && (native || open == bound), id,
                      "active=\(open) depth=\(depth)", detail)
        }
        log.afterInitialLayout(in: window) {
            ccReadSteps([
                (0.9, { check("mount", false); state.detail = true }),
                (0.9, { check("push", false, depth: 2); state.detail = false }),
                (0.9, {
                    check("pop", false)
                    state.current = CoverQuery()
                }),
                // Select the replacement's currently mounted controller after
                // SwiftUI has had a layout pass. The same-turn observations
                // from cover12 are retained in STATUS.
                (0.4, {
                    check("replacementMounted", false)
                    if native { controller()?.isActive = true } else { state.current.open = true }
                }),
                (0.9, { check("replace", true) }),
                (1.1, { check("settled", true); controller()?.isActive = false }),
                (0.9, { check("cancel", false); prior?.makeKey(); log.done() })
            ])
        }
    }
}

@MainActor @_cdecl("cc_selftest_covernative")
public func cc_selftest_covernative() { coverCompareList(true) }
@MainActor @_cdecl("cc_selftest_coverfind")
public func cc_selftest_coverfind() { coverCompareList(false) }
#endif
