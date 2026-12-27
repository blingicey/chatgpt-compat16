import SwiftUI
import Foundation

extension TextField {
    // iOS 16 still owns selection. Retain the application's text binding,
    // prompt, custom label and multiline behavior.
    nonisolated public init(text: Binding<String>, selection: Binding<CCTextSelection?>,
                            prompt: Text?, axis: Axis?, @ViewBuilder label: () -> Label) {
        if let axis {
            self.init(text: text, prompt: prompt, axis: axis, label: label)
        } else {
            self.init(text: text, prompt: prompt, label: label)
        }
    }
}

extension Picker {
    nonisolated public init<C: View>(selection: Binding<SelectionValue>,
                                    @ViewBuilder content: () -> Content,
                                    @ViewBuilder label: () -> Label,
                                    @ViewBuilder currentValueLabel: () -> C) {
        // iOS 16 generates the current value label from the selected item.
        self.init(selection: selection, label: label(), content: content)
    }
}

public struct CCTimeDataSource<Value> {
    let value: Value
    public static var currentDate: CCTimeDataSource<Date> { .init(value: Date()) }
}

extension Text {
    // Snapshot at view construction. Text on iOS 16 has no mechanism to
    // schedule updates at an arbitrary format style's discontinuities.
    @_disfavoredOverload public init<V, F>(_ source: CCTimeDataSource<V>, format: F)
        where V == F.FormatInput, F: CCDiscreteFormatStyle, F.FormatOutput == String {
        self.init(verbatim: format.format(source.value))
    }
}

// The renderer in Tabs18.swift leaves text drawing to iOS 16. No fake runs
// or anchors are published. Keep the preference and query APIs callable.
public protocol CCTextAttribute: Hashable {}

extension Text {
    public func customAttribute<T: CCTextAttribute>(_ value: T) -> Text {
        // Only decorate the marked span, before SwiftUI concatenates it
        // with the surrounding prose. Other markers (e.g. voice) stay inert.
        guard String(reflecting: T.self) == "ClaudeAppChrome.InlineCodeChips.Mark" else { return self }
        // Text.monospaced is native from 16.4. On 16.1–16.3 change only
        // the design, keeping the caller's size and weight. Only 16.0
        // still needs the body-font fallback to produce monospace Text.
        if #available(iOS 16.4, *) { return g16_monospaced(true) }
        if #available(iOS 16.1, *) { return g16_fontDesign(.monospaced) }
        return g16_monospaced(true)
    }
}

extension CCTextLayout.Line {
    public var origin: CGPoint { .zero }
}

extension CCTextLayout.Run {
    // SwiftUICore.swiftinterface 11354. An empty run still has to publish
    // the right associated types to callers using Collection generically.
    public typealias Element = CCTextLayout.RunSlice
    public typealias SubSequence = CCTextLayout.RunSlice
    public subscript(index: Int) -> Element {
        CCTextLayout.RunSlice(run: self, indices: index ..< index &+ 1)
    }
    public subscript(bounds: Range<Int>) -> SubSequence {
        CCTextLayout.RunSlice(run: self, indices: bounds)
    }
    public subscript<T: CCTextAttribute>(key: T.Type) -> T? { nil }
}

extension CCTextLayout {
    public struct RunSlice: RandomAccessCollection, Equatable {
        public typealias Element = CCTextLayout.RunSlice
        public typealias SubSequence = CCTextLayout.RunSlice
        public var run: Run
        public var indices: Range<Int>
        public init(run: Run, indices: Range<Int>) {
            self.run = run
            self.indices = indices
        }
        public var startIndex: Int { indices.lowerBound }
        public var endIndex: Int { indices.upperBound }
        public subscript(index: Int) -> Self {
            Self(run: run, indices: index ..< index &+ 1)
        }
        public subscript(bounds: Range<Int>) -> Self {
            Self(run: run, indices: bounds)
        }
        public var typographicBounds: TypographicBounds { run.typographicBounds }
    }
}

public struct CCTextLayoutKey: PreferenceKey {
    public struct AnchoredLayout: Equatable {
        public var origin: Anchor<CGPoint>
        public var layout: CCTextLayout
    }
    public typealias Value = [AnchoredLayout]
    public static let defaultValue: Value = []
    public static func reduce(value: inout Value, nextValue: () -> Value) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    public func accessibilityHint(_ hint: Text, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityHint(hint) : accessibilityAddTraits([])
    }
    public func accessibilityInputLabels(_ labels: [Text], isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityInputLabels(labels) : accessibilityAddTraits([])
    }
    public func accessibilityActivationPoint(_ point: UnitPoint, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityActivationPoint(point) : accessibilityAddTraits([])
    }
    public func accessibilityRespondsToUserInteraction(_ responds: Bool, isEnabled: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        isEnabled ? accessibilityRespondsToUserInteraction(responds) : accessibilityAddTraits([])
    }
}

extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
    public func accessibilityHint(_ hint: Text, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityHint(hint) : self
    }
    public func accessibilityLabel(_ label: Text, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityLabel(label) : self
    }
    public func accessibilityHidden(_ hidden: Bool, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityHidden(hidden) : self
    }
    public func accessibilityIdentifier(_ identifier: String, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityIdentifier(identifier) : self
    }
    public func accessibilityInputLabels(_ labels: [Text], isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityInputLabels(labels) : self
    }
    public func accessibilityRespondsToUserInteraction(_ responds: Bool, isEnabled: Bool) -> ModifiedContent<Content, Modifier> {
        isEnabled ? accessibilityRespondsToUserInteraction(responds) : self
    }
    public func accessibilityDirectTouch(_ enabled: Bool, options: CCAccessibilityDirectTouchOptions) -> ModifiedContent<Content, Modifier> {
        // Never turn a required extra activation into an immediate direct touch.
        if enabled && !options.contains(.requiresActivation) {
            return accessibilityAddTraits(.allowsDirectInteraction)
        }
        return accessibilityRemoveTraits(.allowsDirectInteraction)
    }
}

public struct CCAccessibilityDirectTouchOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let requiresActivation = Self(rawValue: 2)
}

extension AccessibilityTraits {
    public static var isToggle: Self { .isButton }
    public static var isTabBar: Self { [] }
}
