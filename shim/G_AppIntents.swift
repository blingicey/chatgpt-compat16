import AppIntents
import Foundation
import UniformTypeIdentifiers

// SDK 487-527. The 16 runtime has no isDiscoverable requirement slot.
extension AppIntent {
    public static var g16_isDiscoverable: Bool { true }
}

public protocol CCAssistantEnum: AppEnum {}
public protocol CCAssistantEntity: AppEntity {}
public protocol CCAssistantIntent: AppIntent {}
public protocol CCAssistantSchemaEnum: CCAssistantEnum {
    static var isAssistantOnly: Bool { get }
}
public protocol CCAssistantSchemaEntity: CCAssistantEntity {
    static var isAssistantOnly: Bool { get }
}
public protocol CCAssistantSchemaIntent: CCAssistantIntent {
    static var isAssistantOnly: Bool { get }
}
extension CCAssistantSchemaEnum {
    public static var isAssistantOnly: Bool { false }
    public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Option" }
}
extension CCAssistantSchemaEntity {
    public static var isAssistantOnly: Bool { false }
    public static var typeDisplayRepresentation: TypeDisplayRepresentation { "Item" }
}
extension CCAssistantSchemaIntent {
    public static var isAssistantOnly: Bool { false }
}

public protocol CCLiveActivityIntent: SystemIntent {}
public protocol CCAudioRecordingIntent: SystemIntent {}
public protocol CCAudioPlaybackIntent: SystemIntent {}
public protocol CCControlConfigurationIntent: AppIntent {
    associatedtype NeverResult where NeverResult == Never
}
public protocol CC_IntentValueRepresentable: _IntentValue {
    static var allIntentValueTypes: [any _IntentValue.Type] { get }
    var asIntentValue: any _IntentValue { get }
}

extension DisplayRepresentation {
    public init(title: LocalizedStringResource, subtitle: LocalizedStringResource?,
                image: DisplayRepresentation.Image?, g16_synonyms: [LocalizedStringResource]) {
        self.init(title: title, subtitle: subtitle, image: image)
    }
}
extension EntityProperty where Value.ValueType == IntentPerson {
    public convenience init() { self.init(title: "Person") }
}

extension IntentFile {
    public var g16_availableContentTypes: [UTType] { [type ?? .data] }

    public func g16_withFile<Result>(contentType: UTType, allowOpenInPlace: Bool,
        fileHandler: @escaping (URL, Bool) async throws -> Result) async throws -> Result {
        // The 16.5 tbd has IntentFile.data/type/fileURL but no exported
        // IntentFileError case tags. Avoid introducing a new dependency.
        guard (type ?? .data).conforms(to: contentType) else { throw CocoaError(.fileReadUnknown) }
        if allowOpenInPlace, let source = fileURL {
            return try await fileHandler(source, true)
        }
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: folder) }
        let leaf = (filename as NSString).lastPathComponent
        let file = folder.appendingPathComponent(["", "/", ".", ".."].contains(leaf) ? "file" : leaf)
        if let source = fileURL {
            try manager.copyItem(at: source, to: file)
        } else {
            try data.write(to: file, options: .atomic)
        }
        return try await fileHandler(file, false)
    }
}
