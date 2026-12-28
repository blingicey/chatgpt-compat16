// Functions iOS 16 has, but which behave differently from the systems the apps were built for. tools/patch_bin.py renames
// an app's import of each to the cc16_ name used here (apps/*/data/redirect_*.tsv), so that uses of the original names
// inside this library still reach the system.
//
// Adapted from px86-dev/Encore-Lite (GPL-3.0) at 45d16b3:
//   shims/mobile/AttributedSubstring.swift, shims/subviews/GesturePriority.swift, shims/subviews/ModelBinding.swift,
//   shims/mobile/SymbolImages.swift and shims/mobile/TaskLocals.swift.
// Changes: names of our own instead of Apple's, so no lookup of the originals is needed; the symbol names come from the
// table in Glyph16.m; the Observable check uses the conformance in libswiftObservation; see also TaskLocals16.c.
import Foundation
import SwiftUI
import UIKit

// MARK: - AttributedSubstring.setAttributes(_:)

// For a range that is the string's first "\n", iOS 16 looks for the paragraph before it and ends the app. Claude asks for
// that range when it opens a conversation.
extension AttributedSubstring {
    @_silgen_name("cc16_setAttributes")
    public mutating func cc16SetAttributes(_ attributes: AttributeContainer) {
        // One character has one run. Taking away what it has and adding the new ones does not look for paragraphs.
        if startIndex == base.startIndex, characters.count == 1, characters.first == "\n", let old = runs.first?.attributes {
            replaceAttributes(old, with: attributes)
        } else {
            setAttributes(attributes)
        }
    }
}

// MARK: - View.highPriorityGesture(_:including:)

// A long press with priority over a button, `Button(…).highPriorityGesture(LongPressGesture(…).onEnded { … })`. Since iOS
// 18 a short tap makes the long press fail and the button gets it. On iOS 16 the button never does. Here the press is
// recognized beside the button instead, and once it has succeeded the button is shut off until the finger lifts, so that a
// long press does not also run the button's action.
private protocol CCLongPressBased {}
extension LongPressGesture: CCLongPressBased {}
extension _EndedGesture: CCLongPressBased where Content: CCLongPressBased {}
extension _ChangedGesture: CCLongPressBased where Content: CCLongPressBased {}
extension GestureStateGesture: CCLongPressBased where Base: CCLongPressBased {}

private func ccLongPress(in gesture: Any, depth: Int = 0) -> LongPressGesture? {
    if let press = gesture as? LongPressGesture { return press }
    guard depth < 6 else { return nil }
    for child in Mirror(reflecting: gesture).children {
        if let press = ccLongPress(in: child.value, depth: depth + 1) { return press }
    }
    return nil
}

// The gesture is erased. With its own type in it, iOS 16's runtime would look up that type's conformance to Gesture to
// name the result of the calls below, and an app may have left the record out.
private struct CCLongPressPriority: ViewModifier {
    let gesture: AnyGesture<Void>
    let mask: GestureMask
    let press: LongPressGesture
    @GestureState private var held = false

    func body(content: Content) -> some View {
        content
            .highPriorityGesture(TapGesture(), including: held ? .gesture : .subviews)
            .simultaneousGesture(gesture, including: mask)
            .simultaneousGesture(press.sequenced(before: DragGesture(minimumDistance: 0))
                .updating($held) { value, held, _ in
                    guard case .second = value, !held else { return }
                    held = true
                    let length = press.minimumDuration
                    guard Thread.isMainThread else { return }
                    MainActor.assumeIsolated { CCGestureAnchorView.longPressSucceeded(after: length) }
                }, including: mask)
    }
}

private struct CCGesturePriority: ViewModifier {
    let gesture: AnyGesture<Void>
    let mask: GestureMask
    let press: LongPressGesture?

    @ViewBuilder func body(content: Content) -> some View {
        if let press {
            content.modifier(CCLongPressPriority(gesture: gesture, mask: mask, press: press))
        } else {
            content.highPriorityGesture(gesture, including: mask)
        }
    }
}

extension View {
    // Exported as cc16_highPriorityGesture, and its result type as cc16_highPriorityGestureType (tools/redirects.py).
    public func cc16HighPriorityGesture<T: Gesture>(_ gesture: T, including mask: GestureMask) -> some View {
        modifier(CCGesturePriority(gesture: AnyGesture(gesture.map { _ in }), mask: mask,
                                   press: T.self is any CCLongPressBased.Type ? ccLongPress(in: gesture) : nil))
    }
}

// MARK: - Binding.subscript(dynamicMember:)

// `$router.path`, where `@State var router` holds an Observable object. iOS 16 makes a binding that leads through the
// state, and since the state still holds the same object it takes the binding for unchanged: NavigationStack(path:) never
// sees a new path. Lead to the object instead, as Bindable does.
@_silgen_name("cc16_is_observable") private func ccIsObservable(_ type: UnsafeRawPointer) -> Bool

extension Binding {
    @_silgen_name("cc16_bindingMember")
    public func cc16Member<Subject>(_ keyPath: WritableKeyPath<Value, Subject>) -> Binding<Subject> {
        guard Self.cc16HoldsModel else { return self[dynamicMember: keyPath] }
        let model = self
        return Binding<Subject>(get: { model.wrappedValue[keyPath: keyPath] }, set: { value, transaction in
            withTransaction(transaction) {
                var object = model.wrappedValue
                object[keyPath: keyPath] = value
            }
        })
    }

    /// Whether the value is an object that views follow by what they read of it.
    private static var cc16HoldsModel: Bool {
        Value.self is AnyClass && ccIsObservable(unsafeBitCast(Value.self, to: UnsafeRawPointer.self))
    }
}

// MARK: - Image(systemName:)

// SwiftUI on iOS 16 gives up on a name it does not list, before the lookup that Glyph16.m extends for UIKit.
@_silgen_name("cc16_symbol_name") private func ccSymbolName(_ name: UnsafePointer<CChar>) -> UnsafePointer<CChar>?

extension Image {
    @_silgen_name("cc16_systemImage")
    public init(cc16SystemName name: String) {
        let older = name.withCString { ccSymbolName($0) }.map { String(cString: $0) }
        self.init(systemName: older ?? name)
    }
}

extension Label where Title == Text, Icon == Image {
    @_silgen_name("cc16_systemLabel")
    public init<S: StringProtocol>(cc16Title title: S, systemImage name: String) {
        let older = name.withCString { ccSymbolName($0) }.map { String(cString: $0) }
        self.init(title, systemImage: older ?? name)
    }
}

// MARK: - TaskLocal.withValue

// Inside the body of a task group iOS 16's own ends the app. TaskLocals16.c makes a value set there last long enough.
@_silgen_name("cc16_in_task_group") private func ccInTaskGroup() -> Bool
@_silgen_name("cc16_localPush") private func ccPush<Value>(_ key: UnsafeRawPointer, _ value: __owned Value)
@_silgen_name("cc16_localPop") private func ccPop()

extension TaskLocal {
    private var cc16Key: UnsafeRawPointer { UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque()) }

    @_silgen_name("cc16_withValue")
    public func cc16WithValue<R>(_ value: Value, operation: () throws -> R, file: String, line: UInt) rethrows -> R {
        guard ccInTaskGroup() else { return try withValue(value, operation: operation, file: file, line: line) }
        ccPush(cc16Key, value)
        defer { ccPop() }
        return try operation()
    }
    /// For withValue(_:operation:isolation:file:line:) in Concurrency6.swift. nil: not in a task group.
    func cc16WithValue<R>(_ value: Value, isolation: isolated (any Actor)?, operation: () async throws -> R) async rethrows -> R? {
        guard ccInTaskGroup() else { return nil }
        ccPush(cc16Key, value)
        defer { ccPop() }
        return try await operation()
    }
}
