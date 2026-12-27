// Adapted from px86-dev/Encore-Lite shims/subviews/Search.swift at af53e2a (GPL-3.0). Changes: scope to the visible navigation item, expire pending commands on reuse, keep native dismissal.
import SwiftUI
import UIKit

// A descendant of the native searchable sees the correct isSearching and
// dismissSearch environment, including user cancellation. Avoid publishing
// intermediate UISearchController KVO values back into a presenting stack.
struct CCSearchActivity16: View {
    @Binding var presented: Bool
    @Environment(\.isSearching) private var active
    @Environment(\.dismissSearch) private var dismiss
    nonisolated init(presented: Binding<Bool>) { _presented = presented }

    var body: some View {
        CCSearchDriver16(request: presented && !active ? $presented : nil)
            .onChange(of: active, initial: false) { _, value in
                if presented != value { presented = value }
            }
            .onChange(of: presented, initial: false) { _, value in
                if !value && active { dismiss() }
            }
    }
}

private struct CCSearchDriver16: UIViewRepresentable {
    let request: Binding<Bool>?
    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) {
        view.request(request)
        view.watch()
    }
    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.detach() }

    final class Anchor: UIView {
        private var pending: Binding<Bool>?
        private var generation = 0
        private weak var observed: UISearchController?
        private var observation: NSKeyValueObservation?
        private var revision = 0
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { detach() } else { watch() }
        }
        func detach() {
            revision &+= 1
            observation = nil
            observed = nil
            request(nil)
        }
        func watch() {
            guard window != nil, observed == nil || controller !== observed else { return }
            observation = nil
            observed = nil
            revision &+= 1
            observe(revision, 0)
        }
        // An externally activated controller can show the bar without entering
        // the field. On 16.x that leaves isSearching false. Finish entering
        // only this item's newly active field. The environment remains the
        // sole source of binding writes, never a transient KVO value.
        private func observe(_ token: Int, _ attempt: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0 : 0.05)) { [weak self] in
                guard let self, self.revision == token, self.window != nil else { return }
                guard let sc = self.controller else {
                    if attempt < 12 { self.observe(token, attempt + 1) }
                    return
                }
                self.observed = sc
                self.observation = sc.observe(\.isActive, options: [.old, .new]) { [weak self] c, change in
                    guard change.oldValue == false, change.newValue == true,
                          let self, self.pending == nil else { return }
                    let serial = self.generation
                    DispatchQueue.main.async { [weak self, weak c] in
                        guard let self, let c, self.generation == serial, self.revision == token,
                              self.controller === c, c.isActive, !c.isBeingDismissed,
                              !c.searchBar.searchTextField.isFirstResponder else { return }
                        _ = c.searchBar.becomeFirstResponder()
                    }
                }
            }
        }
        private var controller: UISearchController? {
            guard window != nil else { return nil }
            var node = next
            while let parent = node {
                if let owner = parent as? UIViewController, let sc = owner.navigationItem.searchController {
                    guard owner.navigationController?.topViewController === owner,
                          owner.viewIfLoaded?.window === window,
                          owner.presentedViewController == nil || owner.presentedViewController === sc
                    else { return nil }
                    return sc
                }
                if parent is UINavigationController { break }
                node = parent.next
            }
            return nil
        }
        func request(_ next: Binding<Bool>?) {
            if pending == nil && next == nil { return }
            let opening = pending == nil && next != nil
            pending = next
            if next != nil && !opening { return }
            generation &+= 1
            if opening { activate(generation, attempt: 0) }
        }
        private func activate(_ token: Int, attempt: Int) {
            // The navigation item can be installed later than the content.
            DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 0 : 0.05)) { [weak self] in
                guard let self, self.generation == token else { return }
                // A cancel can update the binding before the next render.
                guard self.pending?.wrappedValue == true else { self.request(nil); return }
                guard let sc = self.controller, !sc.isBeingDismissed,
                      sc.searchBar.window != nil || sc.viewIfLoaded != nil else {
                    if attempt < 12 { self.activate(token, attempt: attempt + 1) }
                    else { self.pending = nil }
                    return
                }
                if !sc.isActive { sc.isActive = true }
                DispatchQueue.main.async { [weak self, weak sc] in
                    guard let self, self.generation == token else { return }
                    defer { self.pending = nil }
                    guard let sc, sc.isActive, !sc.isBeingDismissed, self.controller === sc,
                          self.pending?.wrappedValue == true else { return }
                    _ = sc.searchBar.becomeFirstResponder()
                }
            }
        }
    }
}

#if targetEnvironment(simulator)
// Exercise the same anchor with a UIKit navigation item installed independently
// of SwiftUI updates. There must be no extra update after a late attachment.
@MainActor func ccSearchTestDriver16() -> (UIView, @MainActor (Binding<Bool>?) -> Void) {
    let anchor = CCSearchDriver16.Anchor()
    return (anchor, { binding in
        anchor.request(binding)
        anchor.watch()
    })
}
#endif
