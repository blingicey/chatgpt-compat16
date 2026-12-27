#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCSearchReport: ObservableObject {
    @Published var query = ""
    @Published var open = false
    var writes: [Bool] = []
    var observer: NSKeyValueObservation?
    var transitions: [Bool] = []
}
private struct CCSearchScreen: View {
    @ObservedObject var model: CCSearchReport
    var body: some View {
        NavigationStack {
            Color.blue.navigationTitle("Find")
                .searchable(text: $model.query, isPresented: Binding(get: { model.open }, set: {
                    model.writes.append($0)
                    model.open = $0
                }), placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Local search"))
        }
    }
}

@MainActor @_cdecl("cc_selftest_searchpresentation")
public func cc_selftest_searchpresentation() {
    let log = CCRoundLog("searchpresentation", afterHost: true, timeout: 40), model = CCSearchReport()
    _ = log.host(CCSearchScreen(model: model), staged: true) { w in
        @MainActor func search(_ vc: UIViewController) -> UISearchController? {
            if let c = vc.navigationItem.searchController { return c }
            for child in vc.children {
                if let c = search(child) { return c }
            }
            return nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
            log.afterInitialLayout(in: w) {
                guard let host = w.rootViewController, let sc = search(host) else {
                    log.check(false, "mount", "native search controller", "missing")
                    log.done()
                    return
                }
                model.observer = sc.observe(\.isActive) { [weak model, weak log] c, _ in
                    if let model, (model.transitions.last ?? false) != c.isActive { model.transitions.append(c.isActive) }
                    log?.trace("change active=\(c.isActive) presenting=\(c.isBeingPresented) dismissing=\(c.isBeingDismissed) binding=\(String(describing: model?.open))")
                }
                @MainActor func check(_ name: String, _ expected: Bool, _ writes: [Bool]) {
                    log.trace("check \(name) presenting=\(sc.isBeingPresented) dismissing=\(sc.isBeingDismissed) live=\(search(host) === sc)")
                    log.check(sc.isActive == expected && model.open == expected && model.writes == writes,
                              name, "active=\(expected) writes=\(writes)",
                              "active=\(sc.isActive) binding=\(model.open) writes=\(model.writes)")
                }
                let steps: [@MainActor () -> Void] = [
                    {
                        check("initial", false, [])
                        model.open = true
                    }, {
                        check("open", true, [])
                        sc.isActive = false
                    }, {
                        check("cancel", false, [false])
                        sc.isActive = true
                    }, {
                        check("activate", true, [false, true])
                        model.open = false
                    }, {
                        check("dismiss", false, [false, true])
                        log.check(model.transitions == [true, false, true, false], "transitions",
                                  "single open and close per cycle", "states=\(model.transitions)")
                        model.observer = nil
                        sc.isActive = false
                        log.done()
                    }
                ]
                @MainActor func run(_ i: Int) {
                    guard !w.isHidden else { return }
                    steps[i]()
                    if i + 1 < steps.count {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { run(i+1) }
                    }
                }
                run(0)
            }
        }
    }
}
#endif
