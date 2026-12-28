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
        // Keep the binding until SwiftUI closes the request. A newer edit
        // consumes its focus intent even if the binding remains true.
        private var requestBinding: Binding<Bool>?
        private var requested = false
        private weak var external: UISearchController?
        private weak var observedItem: UINavigationItem?
        private var itemObservation: NSKeyValueObservation?
        private weak var observed: UISearchController?
        private var observation: NSKeyValueObservation?
        private var generation = 0
        private var queued = false
        private var attempts = 0
        // The editor in use when the request was made (composer, then the
        // search button). The request replaces it; only a later edit wins.
        private weak var replaced: UIView?

        // A navigation transition can remove and reinsert the same view
        // without another updateUIView. Keep its live request across that
        // gap, but never carry focus to a different window.
        private weak var origin: UIWindow?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            stopWatchingController()
            guard let window else { return }
            if origin !== window {
                if origin != nil { consume() }
                stopWatchingWindow()
                origin = window
                if requested { replaced = editor(in: window) }
                let center = NotificationCenter.default
                center.addObserver(self, selector: #selector(ready(_:)), name: UIWindow.didBecomeKeyNotification, object: window)
                center.addObserver(self, selector: #selector(ready(_:)), name: UIScene.didActivateNotification, object: window.windowScene)
                for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
                    center.addObserver(self, selector: #selector(editBegan(_:)), name: name, object: nil)
                }
            }
            watch()
        }

        private func stopWatchingWindow() {
            for name in [UIWindow.didBecomeKeyNotification, UIScene.didActivateNotification,
                         UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
                NotificationCenter.default.removeObserver(self, name: name, object: nil)
            }
            origin = nil
        }

        private func stopWatchingController() {
            generation &+= 1
            queued = false
            external = nil
            observation = nil
            observed = nil
            itemObservation = nil
            observedItem = nil
        }

        func detach() {
            stopWatchingWindow()
            stopWatchingController()
            requestBinding = nil
            requested = false
            replaced = nil
        }

        private func consume() {
            generation &+= 1
            queued = false
            attempts = 0
            requested = false
            external = nil
            replaced = nil
        }

        @objc private func editBegan(_ note: Notification) {
            guard requested || external != nil, let editor = note.object as? UIView,
                  let scene = origin?.windowScene, editor.window?.windowScene === scene else { return }
            // Our own edit completes the request. Any other edit supersedes
            // it, including one which resigns before our next main-queue turn.
            consume()
        }

        func request(_ next: Binding<Bool>?) {
            let changed = (requestBinding == nil) != (next == nil)
            requestBinding = next
            guard changed else { return }
            consume()
            requested = next != nil
            if requested, let window { replaced = editor(in: window) }
        }

        @objc private func ready(_ note: Notification) { watch() }
        func watch() { schedule(after: 0) }
        private func schedule(after delay: Double) {
            guard !queued, window != nil else { return }
            queued = true
            let token = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.generation == token else { return }
                self.queued = false
                self.reconcile()
            }
        }

        private func waitForAttachment() {
            // Installation can trail the content by more than 600 ms.
            // Keep the intent pending for a real attachment or scene event,
            // with a slow fallback for bars installed without a KVO change.
            // A native activation has no binding to end it: 2.6 s at most.
            attempts += 1
            if !requested && attempts > 17 { consume(); return }
            schedule(after: attempts <= 12 ? 0.05 : 0.4)
        }

        private var visibleItem: UINavigationItem? {
            guard let window else { return nil }
            var node = next
            while let parent = node {
                if let owner = parent as? UIViewController,
                   owner.navigationController?.topViewController === owner {
                    guard owner.viewIfLoaded?.window === window,
                          owner.presentedViewController == nil ||
                          owner.presentedViewController === owner.navigationItem.searchController
                    else { return nil }
                    return owner.navigationItem
                }
                if parent is UINavigationController { break }
                node = parent.next
            }
            return nil
        }

        private func observe(_ item: UINavigationItem?) {
            if item !== observedItem {
                observedItem = item
                itemObservation = item?.observe(\.searchController) { [weak self] _, _ in self?.watch() }
            }
            let sc = item?.searchController
            guard observed !== sc else { return }
            external = nil
            observed = sc
            observation = sc?.observe(\.isActive, options: [.old, .new]) { [weak self] c, change in
                guard let self, self.observed === c, change.oldValue != change.newValue else { return }
                if change.newValue == false {
                    self.consume()
                } else if self.requestBinding == nil, self.visibleItem?.searchController === c {
                    // Native activation can leave isSearching false until the
                    // field enters editing. Never publish intermediate KVO.
                    self.external = c
                    self.attempts = 0
                    self.replaced = self.window.flatMap { self.editor(in: $0) }
                    self.watch()
                }
            }
        }

        private func editor(in view: UIView) -> UIView? {
            if view is UITextInput && view.isFirstResponder { return view }
            for child in view.subviews {
                if let found = editor(in: child) { return found }
            }
            return nil
        }

        private func reconcile() {
            let item = visibleItem
            observe(item)
            guard requested || external != nil else { return }
            if requested && requestBinding?.wrappedValue != true { consume(); return }
            guard let window, !window.isHidden, let scene = window.windowScene,
                  scene.activationState == .foregroundActive else {
                // Only explicit, live SwiftUI requests survive a scene switch.
                external = nil
                return
            }
            // Another window holding the key status is no reason to leave the
            // search closed (an overlay may). Somebody typing in it is: a live
            // request then waits for the end of that edit or for our window.
            if !window.isKeyWindow, let key = scene.keyWindow, editor(in: key) != nil {
                external = nil
                if requested { waitForAttachment() }
                return
            }
            guard let sc = item?.searchController, !sc.isBeingDismissed,
                  sc.viewIfLoaded?.window == nil || sc.viewIfLoaded?.window === window,
                  sc.searchBar.window === window, sc.searchBar.searchTextField.window === window else {
                waitForAttachment()
                return
            }
            let field = sc.searchBar.searchTextField
            if field.isFirstResponder { consume(); return }
            if let current = editor(in: window), current !== replaced { consume(); return }
            if !sc.isActive {
                guard requested else { consume(); return }
                sc.isActive = true
                guard sc.isActive else { waitForAttachment(); return }
                // Check ownership, the scene and any intervening edit again
                // after UIKit changes the presentation hierarchy.
                watch()
                return
            }
            guard !field.isHidden, !field.bounds.isEmpty else {
                waitForAttachment()
                return
            }
            let token = generation
            let accepted = sc.searchBar.becomeFirstResponder()
            guard generation == token else { return }
            if accepted || field.isFirstResponder {
                consume()
            } else {
                // Presentation can temporarily refuse the first attempts.
                waitForAttachment()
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
