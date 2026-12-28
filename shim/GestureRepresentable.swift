// iOS 18 UIGestureRecognizerRepresentable (aliased to CC*). The app's conformances build witness tables
// against this protocol, so the requirements are declared exactly as in the SDK (same order, same actor
// isolation). View.gesture(_:) attaches the recognizer to the enclosing hosting view and only lets it see
// touches that start inside the modified view.
import SwiftUI
import UIKit

@preconcurrency @MainActor public protocol CCUIGestureRecognizerRepresentable {
    associatedtype UIGestureRecognizerType: UIGestureRecognizer
    associatedtype Coordinator = Void
    typealias Context = CCUIGestureRecognizerRepresentableContext<Self>
    typealias CoordinateSpaceConverter = CCUIGestureRecognizerRepresentableCoordinateSpaceConverter
    @MainActor @preconcurrency func makeCoordinator(converter: Self.CoordinateSpaceConverter) -> Self.Coordinator
    @MainActor @preconcurrency func makeUIGestureRecognizer(context: Self.Context) -> Self.UIGestureRecognizerType
    @MainActor @preconcurrency func updateUIGestureRecognizer(_ recognizer: Self.UIGestureRecognizerType, context: Self.Context)
    @MainActor @preconcurrency func handleUIGestureRecognizerAction(_ recognizer: Self.UIGestureRecognizerType, context: Self.Context)
}

extension CCUIGestureRecognizerRepresentable {
    @MainActor @preconcurrency public func updateUIGestureRecognizer(_ recognizer: Self.UIGestureRecognizerType, context: Self.Context) {}
    @MainActor @preconcurrency public func handleUIGestureRecognizerAction(_ recognizer: Self.UIGestureRecognizerType, context: Self.Context) {}
}

extension CCUIGestureRecognizerRepresentable where Self.Coordinator == () {
    @MainActor @preconcurrency public func makeCoordinator(converter: Self.CoordinateSpaceConverter) {}
}

public struct CCUIGestureRecognizerRepresentableContext<Representable: CCUIGestureRecognizerRepresentable> {
    public let coordinator: Representable.Coordinator
    public let converter: CCUIGestureRecognizerRepresentableCoordinateSpaceConverter
}

public struct CCUIGestureRecognizerRepresentableCoordinateSpaceConverter {
    weak var recognizer: UIGestureRecognizer?
    weak var anchor: UIView?

    // The coordinator and make context receive copies before the recognizer
    // exists. Their weak anchor is the same one that later owns it.
    private var installed: UIGestureRecognizer? {
        recognizer ?? (anchor as? CCGestureAnchorView)?.recognizer
    }

    func view(for space: CoordinateSpace) -> UIView? {
        switch space {
        case .global: return anchor?.window
        default: return anchor   // .local; named spaces are not resolvable from UIKit, use the view itself
        }
    }
    public func convert<S: CCCoordinateSpaceProtocol>(globalPoint: CGPoint, to coordinateSpace: S = .local) -> CGPoint {
        guard let a = anchor, let target = view(for: coordinateSpace.coordinateSpace) else { return globalPoint }
        return a.window.map { target.convert(globalPoint, from: $0) } ?? globalPoint
    }
    public func location<S: CCCoordinateSpaceProtocol>(in coordinateSpace: S) -> CGPoint {
        installed?.location(in: view(for: coordinateSpace.coordinateSpace)) ?? .zero
    }
    public func velocity<S: CCCoordinateSpaceProtocol>(in coordinateSpace: S) -> CGPoint? {
        (installed as? UIPanGestureRecognizer)?.velocity(in: view(for: coordinateSpace.coordinateSpace))
    }
    public func translation<S: CCCoordinateSpaceProtocol>(in coordinateSpace: S) -> CGPoint? {
        (installed as? UIPanGestureRecognizer)?.translation(in: view(for: coordinateSpace.coordinateSpace))
    }
}

// Invisible anchor sized like the modified view; it owns the recognizer and installs it on the hosting view.
final class CCGestureAnchorView: UIView, UIGestureRecognizerDelegate {
    var recognizer: UIGestureRecognizer?
    weak var host: UIView?
    private weak var touch: UITouch?
    private var began: TimeInterval = 0
    override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false; backgroundColor = .clear }
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let r = recognizer else { return }
        if window == nil { host?.removeGestureRecognizer(r); host = nil; return }
        var v: UIView? = superview
        while let c = v, !String(describing: type(of: c)).contains("HostingView") { v = c.superview }
        let target = v ?? window
        if target !== host { host?.removeGestureRecognizer(r); target?.addGestureRecognizer(r); host = target }
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard bounds.contains(touch.location(in: self)) else { return false }
        self.touch = touch; began = touch.timestamp
        return true
    }
    // iOS 18: once a SwiftUI long press of the same place has been recognized, lifting the finger is no tap any more.
    // Here both are recognized side by side, because the hosting view has one recognizer for all of SwiftUI's gestures.
    // One that is recognized while the finger has been resting for a while is a long press; a drag that starts at once
    // (for a pressed look) or a button that acts when the finger leaves is not.
    func dropHeldTap(on view: UIView) {
        guard host === view, let tap = recognizer as? UITapGestureRecognizer, tap.state == .possible, tap.isEnabled,
              let touch, touch.phase != .ended, touch.phase != .cancelled,
              ProcessInfo.processInfo.systemUptime - began > 0.3 else { return }
        tap.isEnabled = false       // drops the current touch only
        tap.isEnabled = true
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

// Touch16.m: a SwiftUI gesture of this hosting view was recognized.
@MainActor @_cdecl("cc16_gesture_recognized")
public func cc16GestureRecognized(_ view: UIView) {
    for recognizer in view.gestureRecognizers ?? [] { (recognizer.delegate as? CCGestureAnchorView)?.dropHeldTap(on: view) }
}

struct CCGestureHost<R: CCUIGestureRecognizerRepresentable>: UIViewRepresentable {
    let representable: R

    final class Box: NSObject {
        var representable: R
        var coordinator: R.Coordinator?
        var converter = CCUIGestureRecognizerRepresentableCoordinateSpaceConverter()
        init(_ r: R) { representable = r }
        @MainActor func context() -> R.Context {
            CCUIGestureRecognizerRepresentableContext(coordinator: coordinator!, converter: converter)
        }
        @MainActor @objc func fire(_ g: UIGestureRecognizer) {
            guard let typed = g as? R.UIGestureRecognizerType else { return }
            representable.handleUIGestureRecognizerAction(typed, context: context())
        }
    }

    func makeCoordinator() -> Box { Box(representable) }

    func makeUIView(context: Context) -> CCGestureAnchorView {
        let box = context.coordinator
        let anchor = CCGestureAnchorView(frame: .zero)
        box.converter.anchor = anchor
        box.coordinator = representable.makeCoordinator(converter: box.converter)
        let r = representable.makeUIGestureRecognizer(context: box.context())
        box.converter.recognizer = r
        r.addTarget(box, action: #selector(Box.fire(_:)))
        if r.delegate == nil { r.delegate = anchor }
        anchor.recognizer = r
        return anchor
    }

    func updateUIView(_ anchor: CCGestureAnchorView, context: Context) {
        let box = context.coordinator
        box.representable = representable
        if let r = anchor.recognizer as? R.UIGestureRecognizerType {
            representable.updateUIGestureRecognizer(r, context: box.context())
        }
    }
}

extension View {
    public func gesture<R: CCUIGestureRecognizerRepresentable>(_ representable: R) -> some View {
        background(CCGestureHost(representable: representable))
    }
}
