// iOS 17/18 View modifiers whose arguments are all iOS 16 types: real or closest iOS 16 behaviour,
// identity where the feature has no visible effect at launch. Paired to the originals by tools/aliases.py.
import SwiftUI

// MARK: - accessibility(..., isEnabled:)  (iOS 17)

extension View {
    public func accessibilityHidden(_ hidden: Bool, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityHidden(isEnabled ? hidden : false)
    }
    public func accessibilityIdentifier(_ identifier: String, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityIdentifier(identifier)
    }
    public func accessibilityLabel(_ label: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityLabel(label)
    }
    @_disfavoredOverload
    public func accessibilityLabel<S: StringProtocol>(_ label: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityLabel(Text(label))
    }
    public func accessibilityValue(_ valueDescription: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityValue(valueDescription)
    }
    @_disfavoredOverload
    public func accessibilityValue<S: StringProtocol>(_ value: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityValue(Text(value))
    }
    @_disfavoredOverload
    public func accessibilityHint<S: StringProtocol>(_ hint: S, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityHint(Text(hint))
    }
}

// MARK: - onChange(of:initial:)  (iOS 17)

struct CCOnChange<V: Equatable>: ViewModifier {
    let value: V
    let initial: Bool
    let action: (V, V) -> Void
    @State private var old: V?
    func body(content: Content) -> some View {
        content
            .onAppear {
                if old == nil { old = value; if initial { action(value, value) } }
            }
            .onChange(of: value, perform: { new in
                let prev = old ?? new
                old = new
                action(prev, new)
            })
    }
}

extension View {
    public func onChange<V: Equatable>(of value: V, initial: Bool = false,
                                       _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void) -> some View {
        modifier(CCOnChange(value: value, initial: initial, action: action))
    }
    public func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping () -> Void) -> some View {
        modifier(CCOnChange(value: value, initial: initial, action: { _, _ in action() }))
    }
}

// MARK: - onGeometryChange  (iOS 18, back-deployed only to 16 in source form)

struct CCGeometryWatch<T: Equatable>: View {
    let proxy: GeometryProxy
    let transform: (GeometryProxy) -> T
    let action: (T, T) -> Void
    @State private var last: T?
    var body: some View {
        let v = transform(proxy)
        Color.clear
            .onAppear { if last == nil { last = v; action(v, v) } }
            .onChange(of: v, perform: { new in action(last ?? new, new); last = new })
    }
}

extension View {
    public func onGeometryChange<T: Equatable>(for type: T.Type, of transform: @escaping (GeometryProxy) -> T,
                                              action: @escaping (_ oldValue: T, _ newValue: T) -> Void) -> some View {
        background(GeometryReader { p in CCGeometryWatch(proxy: p, transform: transform, action: action) })
    }
}

// MARK: - identity / nearest equivalent

extension View {
    public func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center) -> some View { self }
    public func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center,
                                       _ length: @escaping (CGFloat, Axis) -> CGFloat) -> some View { self }
    public func containerRelativeFrame(_ axes: Axis.Set, count: Int, span: Int = 1, spacing: CGFloat,
                                       alignment: Alignment = .center) -> some View { self }
    public func focusEffectDisabled(_ disabled: Bool = true) -> some View { self }
    public func labelsVisibility(_ visibility: Visibility) -> some View { self }
    public func scrollClipDisabled(_ disabled: Bool = true) -> some View { self }
    public func scrollIndicatorsFlash(onAppear: Bool) -> some View { self }
    public func scrollTargetLayout(isEnabled: Bool = true) -> some View {
        CCScrollTargets(base: self, enabled: isEnabled)
    }
    public func onScrollVisibilityChange(threshold: Double = 0.5, _ action: @escaping (Bool) -> Void) -> some View {
        ccWatchVisibility(threshold, action)
    }

    public func toolbarVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        var v = AnyView(self)
        for b in bars { v = AnyView(v.toolbar(visibility, for: b)) }
        return v
    }
    public func toolbarBackgroundVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        var v = AnyView(self)
        for b in bars { v = AnyView(v.toolbarBackground(visibility, for: b)) }
        return v
    }

    public func popover<Content: View>(isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                       @ViewBuilder content: @escaping () -> Content) -> some View {
        popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor, arrowEdge: Edge.top, content: content)
    }
    public func popover<Item: Identifiable, Content: View>(item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                                          @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        popover(item: item, attachmentAnchor: attachmentAnchor, arrowEdge: Edge.top, content: content)
    }

    public func searchable(text: Binding<String>, isPresented: Binding<Bool>,
                           placement: SearchFieldPlacement = .automatic, prompt: Text? = nil) -> some View {
        searchable(text: text, placement: placement, prompt: prompt)
    }

    public func navigationDestination<D: Hashable, C: View>(item: Binding<D?>,
                                                           @ViewBuilder destination: @escaping (D) -> C) -> some View {
        navigationDestination(isPresented: Binding(get: { item.wrappedValue != nil },
                                                   set: { if !$0 { item.wrappedValue = nil } })) {
            if let v = item.wrappedValue { destination(v) }
        }
    }
}

// iOS 17 names for the navigation bar item placements
extension ToolbarItemPlacement {
    public static var topBarLeading: ToolbarItemPlacement { .navigationBarLeading }
    public static var topBarTrailing: ToolbarItemPlacement { .navigationBarTrailing }
}

// iOS 18 CustomHoverEffect / View.hoverEffect(_:isEnabled:) (aliased to CC*). Hover is iPad-pointer only; no-op here.
public protocol CCCustomHoverEffect {}
public struct CCAutomaticHoverEffect: CCCustomHoverEffect { public init() {} }
extension CCCustomHoverEffect where Self == CCAutomaticHoverEffect {
    public static var automatic: CCAutomaticHoverEffect { CCAutomaticHoverEffect() }
}
extension View {
    public func hoverEffect<E: CCCustomHoverEffect>(_ effect: E, isEnabled: Bool = true) -> some View { self }
}

// ModifiedContent<_, AccessibilityAttachmentModifier> has its own copies of the isEnabled: overloads (iOS 17).
extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    @_disfavoredOverload
    public func accessibilityLabel<S: StringProtocol>(_ label: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        accessibilityLabel(Text(label))
    }
    public func accessibilityValue(_ valueDescription: Text, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        accessibilityValue(valueDescription)
    }
    @_disfavoredOverload
    public func accessibilityValue<S: StringProtocol>(_ value: S, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        accessibilityValue(Text(value))
    }
}
