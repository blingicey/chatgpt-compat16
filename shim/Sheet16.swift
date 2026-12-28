// Adapted from px86-dev/Encore-Lite shims/subviews/Older16.swift at af53e2a (GPL-3.0). Changes: restore prior values, match only unambiguous detents, retain the native iOS 16.4 path.
import SwiftUI
import UIKit

private var ccSheetOwnersKey16: UInt8 = 0

// Each modifier owns exactly one property. The probe can outlive the sheet
// or move to a different one, so neither the owner nor the undo retains it.
struct CCSheet16: UIViewRepresentable {
    enum Policy: Sendable {
        case corner(CGFloat?)
        case content(UInt8)
        case background(UInt8, PresentationDetent?)
    }
    let policy: Policy
    nonisolated init(_ policy: Policy) { self.policy = policy }
    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: Anchor, context: Context) { view.schedule(policy) }
    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.detach() }

    final class Anchor: UIView {
        // SwiftUI can attach a replacement probe before dismantling the
        // previous one. Transfer the original snapshot, never a modified value.
        private final class Slots {
            weak var corner: Anchor?
            weak var content: Anchor?
            weak var background: Anchor?
        }
        private func claim(_ s: UISheetPresentationController, _ policy: Policy) {
            let slots: Slots
            if let current = objc_getAssociatedObject(s, &ccSheetOwnersKey16) as? Slots { slots = current }
            else {
                slots = Slots()
                objc_setAssociatedObject(s, &ccSheetOwnersKey16, slots, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
            let prior: Anchor?
            switch policy {
            case .corner: prior = slots.corner; slots.corner = self
            case .content: prior = slots.content; slots.content = self
            case .background: prior = slots.background; slots.background = self
            }
            if let prior, prior !== self, prior.owner === s {
                undo = prior.undo
                prior.undo = nil
                prior.owner = nil
                prior.generation &+= 1
            }
            owner = s
        }
        private weak var owner: UISheetPresentationController?
        private var undo: ((UISheetPresentationController) -> Void)?
        private var policy: Policy?
        private var generation = 0
        private weak var confirmed: UISheetPresentationController?
        private var enclosingController: UIViewController? {
            var node = next
            while let parent = node {
                if let vc = parent as? UIViewController { return vc }
                node = parent.next
            }
            return nil
        }
        private var sheet: UISheetPresentationController? {
            guard window != nil else { return nil }
            var node = next
            while let parent = node {
                if let vc = parent as? UIViewController, vc.presentingViewController?.presentedViewController === vc {
                    return vc.isBeingDismissed ? nil : vc.sheetPresentationController
                }
                node = parent.next
            }
            return nil
        }
        private func restore() {
            if let owner { undo?(owner) }
            undo = nil
            owner = nil
        }
        func detach() {
            generation &+= 1
            policy = nil
            confirmed = nil
            restore()
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            generation &+= 1
            if window == nil { confirmed = nil; restore() }
            else if let policy { schedule(policy) }
        }
        func schedule(_ policy: Policy) {
            self.policy = policy
            generation &+= 1
            let token = generation
            DispatchQueue.main.async { [weak self] in
                guard let self, token == self.generation else { return }
                self.apply(policy)
                if #available(iOS 16.1, *) { return }
                self.checkPresentation(policy, token)
            }
        }
        // On 16.0 the first medium presentation was observed with all three
        // defaults intact. Verify once after that presentation. Do not carry
        // a write to another anchor, sheet, policy update or replacement.
        private func checkPresentation(_ policy: Policy, _ token: Int) {
            guard let scope = enclosingController, window != nil else { return }
            let original = sheet
            if let original, confirmed === original { return }
            let hadSheet = original != nil
            let presenting = original?.presentedViewController.isBeingPresented == true
            let verify: @MainActor () -> Void = { [weak self, weak scope, weak original] in
                guard let self, let scope, self.generation == token,
                      self.enclosingController === scope, let current = self.sheet,
                      !hadSheet || original === current else { return }
                self.confirmed = current
                #if targetEnvironment(simulator)
                let before = current.prefersScrollingExpandsWhenScrolledToEdge
                let stop = current.largestUndimmedDetentIdentifier
                let corner = current.preferredCornerRadius
                #endif
                self.apply(policy)
                #if targetEnvironment(simulator)
                if getenv("CC_TEST_HOST") != nil {
                    let key: String, changed: Bool
                    switch policy {
                    case .corner: key = "corner"; changed = corner != current.preferredCornerRadius
                    case .content: key = "expand"; changed = before != current.prefersScrollingExpandsWhenScrolledToEdge
                    case .background: key = "undim"; changed = stop != current.largestUndimmedDetentIdentifier
                    }
                    fputs("[GPTCompat16][sheet16] verify \(key) attached=\(hadSheet) presenting=\(presenting) changed=\(changed)\n", stderr)
                }
                #endif
            }
            if presenting, let transition = original?.presentedViewController.transitionCoordinator,
               transition.animate(alongsideTransition: nil, completion: { context in
                   if !context.isCancelled { DispatchQueue.main.async { verify() } }
               }) { return }
            // No exposed coordinator, including attachment before presentation.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { verify() }
        }
        private func apply(_ policy: Policy) {
            guard let s = sheet else { restore(); return }
            if owner !== s { restore(); claim(s, policy) }
            switch policy {
            case .corner(let radius):
                guard let radius else { restore(); return }
                if undo == nil { undo = { [old = s.preferredCornerRadius] in $0.preferredCornerRadius = old } }
                if s.preferredCornerRadius != radius { s.preferredCornerRadius = radius }
            case .content(let mode):
                guard mode != 0 else { restore(); return }
                if undo == nil {
                    undo = { [old = s.prefersScrollingExpandsWhenScrolledToEdge] in
                        $0.prefersScrollingExpandsWhenScrolledToEdge = old
                    }
                }
                let expand = mode != 2
                if s.prefersScrollingExpandsWhenScrolledToEdge != expand {
                    s.prefersScrollingExpandsWhenScrolledToEdge = expand
                }
            case .background(let mode, let stop):
                guard mode != 0 else { restore(); return }
                let ids = s.detents.map(\.identifier)
                var target: UISheetPresentationController.Detent.Identifier?
                if mode == 1 {
                    if let stop {
                        if stop == .medium { target = .medium }
                        else if stop == .large { target = .large }
                        else {
                            // SwiftUI does not expose a custom detent's UIKit identifier.
                            let custom = ids.filter { $0 != .medium && $0 != .large }
                            if custom.count == 1 { target = custom.first }
                        }
                    } else { target = ids.last }
                    guard let match = target, ids.contains(match) else { restore(); return }
                }
                if undo == nil {
                    undo = { [old = s.largestUndimmedDetentIdentifier] in
                        $0.largestUndimmedDetentIdentifier = old
                    }
                }
                if s.largestUndimmedDetentIdentifier != target { s.largestUndimmedDetentIdentifier = target }
            }
        }
    }
}
