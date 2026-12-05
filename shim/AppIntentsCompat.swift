// AppIntents iOS 17/18 IntentParameter initializers (extra requestDisambiguationDialog / supportedValues
// parameters). They forward to the iOS 16 overloads; the extra arguments only affect Siri/Shortcuts UI.
import AppIntents
import Foundation
import UniformTypeIdentifiers

extension IntentParameter where Value.ValueType: AppEntity {
    public convenience init(title: LocalizedStringResource, description: LocalizedStringResource? = nil,
                            default defaultValue: Value.UnwrappedType? = nil, requestValueDialog: IntentDialog? = nil,
                            requestDisambiguationDialog: IntentDialog? = nil,
                            inputConnectionBehavior: InputConnectionBehavior = .default) {
        self.init(title: title, description: description, default: defaultValue,
                  requestValueDialog: requestValueDialog, inputConnectionBehavior: inputConnectionBehavior)
    }

    public convenience init<Query>(title: LocalizedStringResource, description: LocalizedStringResource? = nil,
                                   default defaultValue: Value.UnwrappedType? = nil, requestValueDialog: IntentDialog? = nil,
                                   requestDisambiguationDialog: IntentDialog? = nil,
                                   inputConnectionBehavior: InputConnectionBehavior = .default, query: Query)
        where Query: EntityQuery, Value.ValueType == Query.Entity {
        self.init(title: title, description: description, default: defaultValue,
                  requestValueDialog: requestValueDialog, inputConnectionBehavior: inputConnectionBehavior)
    }

    public convenience init<OptionsProvider>(title: LocalizedStringResource, description: LocalizedStringResource? = nil,
                                             default defaultValue: Value.UnwrappedType? = nil,
                                             requestValueDialog: IntentDialog? = nil,
                                             requestDisambiguationDialog: IntentDialog? = nil,
                                             inputConnectionBehavior: InputConnectionBehavior = .default,
                                             optionsProvider: OptionsProvider)
        where OptionsProvider: DynamicOptionsProvider, Value.ValueType == OptionsProvider.DefaultValue.ValueType {
        self.init(title: title, description: description, default: defaultValue,
                  requestValueDialog: requestValueDialog, inputConnectionBehavior: inputConnectionBehavior,
                  optionsProvider: optionsProvider)
    }
}

extension IntentParameter where Value.ValueType: AppEnum {
    public convenience init(description: LocalizedStringResource? = nil, default defaultValue: Value.UnwrappedType? = nil,
                            requestValueDialog: IntentDialog? = nil, requestDisambiguationDialog: IntentDialog? = nil,
                            inputConnectionBehavior: InputConnectionBehavior = .default,
                            supportedValues: [Value.ValueType] = Array(Value.ValueType.allCases)) {
        self.init(description: description, default: defaultValue, requestValueDialog: requestValueDialog,
                  inputConnectionBehavior: inputConnectionBehavior)
    }
}

extension IntentParameter where Value.ValueType == IntentFile {
    public convenience init(title: LocalizedStringResource, description: LocalizedStringResource? = nil,
                            default defaultValue: Value.UnwrappedType? = nil,
                            supportedContentTypes: [UTType] = [UTType.item], requestValueDialog: IntentDialog? = nil,
                            inputConnectionBehavior: InputConnectionBehavior = .default) {
        self.init(title: title, description: description, default: defaultValue,
                  requestValueDialog: requestValueDialog, inputConnectionBehavior: inputConnectionBehavior)
    }
}
