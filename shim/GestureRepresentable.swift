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
    private var received: TimeInterval = 0      // when that touch came
    private(set) var pressed = false            // a long press has it
#if targetEnvironment(simulator)
    var ccTraceTouch: (touch: UITouch?, began: TimeInterval)? { received > 0 ? (touch, received) : nil }     // T_HoldTap16.swift
#endif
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
        self.touch = touch; received = ProcessInfo.processInfo.systemUptime; pressed = false
        Self.all.add(self)
        return true
    }
    // iOS 18: once a SwiftUI long press of the same place has succeeded, lifting the finger is no tap any more. Here both
    // are recognized side by side, because the hosting view has one recognizer (`source`) for all of SwiftUI's gestures.
    // Called when that one reports a success with the finger still down. A press of (almost) no length, which only tells
    // that the finger came down, must not cost the tap.
    @objc func cc16_longPressSucceeded(in source: UIGestureRecognizer) {
        guard let tap = recognizer as? UITapGestureRecognizer, tap.state == .possible, let touch,
              touch.phase != .ended, touch.phase != .cancelled,
              let users = touch.gestureRecognizers, users.contains(source), users.contains(tap),
              ProcessInfo.processInfo.systemUptime - received > 0.2 else { return }
        pressed = true
    }
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        if pressed, g === recognizer { return false }
        return super.gestureRecognizerShouldBegin(g)
    }
    // For a long press that goes on after it has succeeded (Redirect16.swift), so that Touch16.m does not hear of it. The
    // finger is the one that has been down for that long.
    private static let all = NSHashTable<CCGestureAnchorView>.weakObjects()
    static func longPressSucceeded(after duration: TimeInterval) {
        let now = ProcessInfo.processInfo.systemUptime
        for anchor in all.allObjects {
            guard now - anchor.received > duration * 0.8, let source = anchor.touch?.gestureRecognizers?.first(where: {
                ($0.state == .began || $0.state == .changed) && $0.numberOfTouches == 1 &&
                NSStringFromClass(type(of: $0)).contains("UIKitGestureRecognizer")
            }) else { continue }
            anchor.cc16_longPressSucceeded(in: source)
        }
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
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
