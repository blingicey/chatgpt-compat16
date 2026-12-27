// AppIntents iOS 18 IntentParameter initializers. iOS 16 has the same labels but takes `default` as a
// compile-time constant (`_const`), so the iOS 18 versions (runtime default) are different symbols.
// Our versions spell one label with a `cc_` prefix (tools/aliases.py maps it back) so that the self.init
// calls below can only resolve to Apple's iOS 16 overloads. The default value is dropped (Shortcuts UI only).
import AppIntents
import Foundation
import UniformTypeIdentifiers

extension IntentParameter where Value.ValueType: AppEntity {
    public convenience init(title: LocalizedStringResource, description: LocalizedStringResource? = nil,
                            default defaultValue: Value.UnwrappedType? = nil, requestValueDialog: IntentDialog? = nil,
                            cc_requestDisambiguationDialog: IntentDialog? = nil,
                            inputConnectionBehavior: InputConnectionBehavior = .default) {
        self.init(title: title, description: description, default: nil, requestValueDialog: requestValueDialog,
                  requestDisambiguationDialog: cc_requestDisambiguationDialog, inputConnectionBehavior: .default)
    }

    public convenience init<Query>(title: LocalizedStringResource, description: LocalizedStringResource? = nil,
                                   default defaultValue: Value.UnwrappedType? = nil, requestValueDialog: IntentDialog? = nil,
                                   cc_requestDisambiguationDialog: IntentDialog? = nil,
                                   inputConnectionBehavior: InputConnectionBehavior = .default, query: Query)
        where Query: EntityQuery, Value.ValueType == Query.Entity {
        self.init(title: title, description: description, default: nil, requestValueDialog: requestValueDialog,
                  requestDisambiguationDialog: cc_requestDisambiguationDialog, inputConnectionBehavior: .default,
                  query: query)
    }

    public convenience init<OptionsProvider>(title: LocalizedStringResource, description: LocalizedStringResource? = nil,
                                             default defaultValue: Value.UnwrappedType? = nil,
                                             requestValueDialog: IntentDialog? = nil,
                                             cc_requestDisambiguationDialog: IntentDialog? = nil,
                                             inputConnectionBehavior: InputConnectionBehavior = .default,
                                             optionsProvider: OptionsProvider)
        where OptionsProvider: DynamicOptionsProvider, Value.ValueType == OptionsProvider.DefaultValue.ValueType {
        self.init(title: title, description: description, requestValueDialog: requestValueDialog,
                  requestDisambiguationDialog: cc_requestDisambiguationDialog, inputConnectionBehavior: .default,
                  optionsProvider: optionsProvider)
    }
}

extension IntentParameter where Value.ValueType: AppEnum {
    public convenience init(description: LocalizedStringResource? = nil, default defaultValue: Value.UnwrappedType? = nil,
                            requestValueDialog: IntentDialog? = nil, requestDisambiguationDialog: IntentDialog? = nil,
                            inputConnectionBehavior: InputConnectionBehavior = .default,
                            cc_supportedValues: [Value.ValueType] = Array(Value.ValueType.allCases)) {
        self.init(description: description, default: nil, requestValueDialog: requestValueDialog,
                  requestDisambiguationDialog: requestDisambiguationDialog, inputConnectionBehavior: .default)
    }
}

extension IntentParameter where Value.ValueType == IntentFile {
    public convenience init(title: LocalizedStringResource, description: LocalizedStringResource? = nil,
                            default defaultValue: Value.UnwrappedType? = nil,
                            cc_supportedContentTypes: [UTType] = [UTType.item], requestValueDialog: IntentDialog? = nil,
                            inputConnectionBehavior: InputConnectionBehavior = .default) {
        self.init(title: title, description: description, default: nil, supportedTypeIdentifiers: ["public.item"],
                  requestValueDialog: requestValueDialog, inputConnectionBehavior: .default)
    }
}

// iOS 17: AppShortcut(intent:phrases:shortTitle:systemImageName:) with non-optional title/image.
// iOS 16's overload has the same labels with optionals (`_const` image name) -> forward, image dropped.
extension AppShortcut {
    public init<Intent: AppIntent>(intent: Intent, phrases: [AppShortcutPhrase<Intent>],
                                   cc_shortTitle: LocalizedStringResource, systemImageName: String) {
        self.init(intent: intent, phrases: phrases, shortTitle: cc_shortTitle, systemImageName: nil)
    }
}

// iOS 17 AppShortcutsBuilder entry points (iOS 16 only has buildBlock(AppShortcut...)).
extension AppShortcutsBuilder {
    public static func buildExpression(_ expression: AppShortcut) -> [AppShortcut] { [expression] }
    public static func buildBlock(_ components: [AppShortcut]...) -> [AppShortcut] { components.flatMap { $0 } }
}

// iOS 18 IntentParameterDependency / IntentProjection. Only used by Shortcuts to resolve option lists
// that depend on another parameter; on iOS 16 there is no such query, so the projection is always nil.
@dynamicMemberLookup
public final class CCIntentProjection<Intent: AppIntent> {
    public subscript<V: _IntentValue>(dynamicMember keyPath: KeyPath<Intent, V>) -> V.UnwrappedType {
        ccFatalAPI("AppIntents.IntentProjection.subscript(dynamicMember:)")
    }
}

@propertyWrapper
public final class CCIntentParameterDependency<Intent: AppIntent> {
    public init<V, P>(_ keyPath: KeyPath<Intent, P>) where V: _IntentValue, V: Sendable, P: IntentParameter<V> {}
    public var wrappedValue: CCIntentProjection<Intent>? { nil }
}

// iOS 18 IndexedEntity (Spotlight indexing of app entities). Requirements in Apple's order so the app's
// resilient witness tables line up; indexing is a no-op on iOS 16.
import CoreSpotlight

public protocol CCIndexedEntity: AppEntity {
    var attributeSet: CSSearchableItemAttributeSet { get }
    var hideInSpotlight: Bool { get }
}

extension CCIndexedEntity {
    public var defaultAttributeSet: CSSearchableItemAttributeSet { CSSearchableItemAttributeSet(contentType: .item) }
    public var attributeSet: CSSearchableItemAttributeSet { defaultAttributeSet }
    public var hideInSpotlight: Bool { false }
}

extension CSSearchableIndex {
    public func indexAppEntities<T: CCIndexedEntity>(_ entities: [T], priority: Int = 0) async throws {}
    public func deleteAppEntities<T: CCIndexedEntity>(ofType type: T.Type) async throws {}
}
