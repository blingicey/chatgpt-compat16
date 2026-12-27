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
    func updateUIView(_ view: Anchor, context: Context) { view.request(request) }
    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.request(nil) }

    final class Anchor: UIView {
        private var pending: Binding<Bool>?
        private var generation = 0
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { request(nil) }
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
