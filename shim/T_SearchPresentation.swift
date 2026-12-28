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
    let log = CCRoundLog("searchpresentation", afterHost: true, timeout: 45), model = CCSearchReport()
    _ = log.host(CCSearchScreen(model: model), staged: true) { w in
        let prior = w.windowScene?.windows.first(where: { $0.isKeyWindow })
        w.windowLevel = UIWindow.Level(rawValue: 1)
        w.makeKeyAndVisible()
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
                    prior?.makeKey()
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
                        ccSearchFocusCases16(log, w, prior)
                    }
                ]
                @MainActor func run(_ i: Int) {
                    guard !w.isHidden else { return }
                    // UIKit ignores isActive during its own transition, which a slow machine stretches.
                    if sc.isBeingDismissed || sc.isBeingPresented {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { run(i) }
                        return
                    }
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

@MainActor private func ccSearchFocusCases16(_ log: CCRoundLog, _ w: UIWindow, _ prior: UIWindow?) {
    let owner = UIViewController()
    owner.definesPresentationContext = true
    let first = UISearchController(searchResultsController: nil)
    let late = UISearchController(searchResultsController: nil)
    owner.navigationItem.searchController = first
    owner.navigationItem.hidesSearchBarWhenScrolling = false
    let (anchor, request) = ccSearchTestDriver16()
    let editor = UITextView(frame: CGRect(x: 12, y: 205, width: 250, height: 72))
    editor.inputView = UIView(frame: .zero)
    owner.view.addSubview(anchor)
    owner.view.addSubview(editor)
    w.rootViewController = UINavigationController(rootViewController: owner)
    let elsewhere = UITextView(frame: CGRect(x: 12, y: 80, width: 200, height: 40))
    elsewhere.inputView = UIView(frame: .zero)
    prior?.addSubview(elsewhere)
    prior?.makeKey()
    @MainActor func check(_ name: String, _ sc: UISearchController, _ ok: Bool) {
        log.check(ok, name, "search focus follows current editor and key window",
                  "key=\(w.isKeyWindow) active=\(sc.isActive) search=\(sc.searchBar.searchTextField.isFirstResponder) editor=\(editor.isFirstResponder)")
    }
    ccReadSteps([
        // Another window is key and nobody types there: the search opens.
        (0.35, {
            check("notKey", first, !w.isKeyWindow && prior?.isKeyWindow == true)
            request(.constant(true))
        }),
        (0.9, {
            check("nonKeyIdle", first, first.isActive && first.searchBar.searchTextField.isFirstResponder)
            request(nil)
            first.isActive = false
        }),
        // Somebody types there: it waits for the end of that edit.
        (0.75, {
            prior?.makeKey()
            check("elsewhere", first, elsewhere.becomeFirstResponder() && !w.isKeyWindow)
            request(.constant(true))
        }),
        (0.75, {
            check("typingElsewhere", first, !w.isKeyWindow && !first.isActive && elsewhere.isFirstResponder)
            elsewhere.resignFirstResponder()
            check("stillNotKey", first, !w.isKeyWindow)
        }),
        (1.2, {
            check("typingEnded", first, first.isActive && first.searchBar.searchTextField.isFirstResponder)
            request(nil)
            first.isActive = false
        }),
        // Or for our window to become key.
        (0.75, {
            prior?.makeKey()
            check("elsewhereAgain", first, elsewhere.becomeFirstResponder() && !w.isKeyWindow)
            request(.constant(true))
        }),
        (0.75, {
            check("nonKey", first, !w.isKeyWindow && !first.isActive && elsewhere.isFirstResponder)
            w.makeKey()
        }),
        (0.9, {
            check("keyReturn", first, w.isKeyWindow && first.isActive && first.searchBar.searchTextField.isFirstResponder)
            request(nil)
            first.isActive = false
        }),
        (0.75, {
            owner.navigationItem.searchController = nil
            request(.constant(true))
        }),
        (1.3, {
            owner.navigationItem.searchController = late
            owner.navigationItem.hidesSearchBarWhenScrolling = false
        }),
        (1.1, {
            check("lateAttach", late, late.isActive && late.searchBar.searchTextField.isFirstResponder)
            request(nil)
            late.isActive = false
        }),
        (0.75, {
            request(.constant(true))
            check("newEdit", late, editor.becomeFirstResponder())
        }),
        (0.75, {
            check("keepEdit", late, editor.isFirstResponder && !late.searchBar.searchTextField.isFirstResponder)
            request(nil)
            late.isActive = false
            editor.resignFirstResponder()
        }),
        (0.75, {
            late.isActive = true
            check("externalEdit", late, editor.becomeFirstResponder())
        }),
        (0.75, {
            check("externalKeep", late, editor.isFirstResponder && !late.searchBar.searchTextField.isFirstResponder)
            late.isActive = false
            editor.resignFirstResponder()
        }),
        // Composer in use, then the search button: the request takes over.
        (0.75, { check("editing", late, !late.isActive && editor.becomeFirstResponder()) }),
        (0.4, { request(.constant(true)) }),
        (0.9, {
            check("replaceEdit", late, late.isActive && late.searchBar.searchTextField.isFirstResponder && !editor.isFirstResponder)
            // After it, a tap on the editor wins even with the binding still true.
            check("editorAgain", late, editor.becomeFirstResponder())
        }),
        (0.75, {
            check("editorKept", late, editor.isFirstResponder && !late.searchBar.searchTextField.isFirstResponder)
            request(nil)
            late.isActive = false
            editor.resignFirstResponder()
            elsewhere.removeFromSuperview()
            prior?.makeKey()
            log.done()
        })
    ])
}
#endif
