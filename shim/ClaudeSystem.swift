import Foundation
import AppIntents
import WidgetKit
import PhotosUI
import ActivityKit

// The iOS 18 shorthand has no title. Preserve the description, dialog and input
// options in the iOS 16 overload. Its _const arguments cannot use runtime values.
extension IntentParameter where Value.ValueType == String {
    public convenience init(description: LocalizedStringResource?, default defaultValue: Value.UnwrappedType?,
                            g16_inputOptions: String.IntentInputOptions?, requestValueDialog: IntentDialog?,
                            inputConnectionBehavior: InputConnectionBehavior) {
        self.init(title: description ?? "Text", description: description, default: nil,
                  inputOptions: g16_inputOptions, requestValueDialog: requestValueDialog,
                  inputConnectionBehavior: .default)
    }
}

public protocol CCProgressReportingIntent: AppIntent {}
extension CCProgressReportingIntent {
    public var progress: Progress { Progress.current() ?? Progress(totalUnitCount: -1) }
}

// These configuration intents describe extensions. The host can read the
// descriptor but iOS 16 cannot perform the configuration as an action.
public protocol CCWidgetConfigurationIntent: AppIntent {
    associatedtype NeverResult where NeverResult == Never
}
extension CCWidgetConfigurationIntent {
    public func perform() async throws -> Never { throw CocoaError(.featureUnsupported) }
}
extension CCControlConfigurationIntent {
    public func perform() async throws -> Never { throw CocoaError(.featureUnsupported) }
}

public protocol CCCustomURLRepresentationParameterConvertible {
    var urlRepresentationParameter: String? { get async }
}
public protocol CCURLRepresentableEnum: AppEnum, CCCustomURLRepresentationParameterConvertible {
    static var urlRepresentation: CCEnumURLRepresentation<Self> { get }
}
public struct CCEnumURLRepresentation<Enum: AppEnum> {
    let value: String
    public init(stringLiteral value: String) { self.value = value }
}
extension CCURLRepresentableEnum {
    public var urlRepresentationParameter: String? { rawValue as? String }
}

// Only the type, initializer and AppIntent conformance are imported. Do not
// open a URL from inside a shortcut when the system has no OpenURLIntent.
public struct CCOpenURLIntent: AppIntent {
    public static var title: LocalizedStringResource { "Open URL" }
    let url: URL?
    public init() { url = nil }
    public init(_ url: URL) { self.url = url }
    public func perform() async throws -> IntentResultContainer<Never, Never, Never, Never> {
        throw CocoaError(.featureUnsupported)
    }
}

public struct CCControlInfo {
    public let kind: String
    public func configurationIntent<Intent: CCControlConfigurationIntent>(of intentType: Intent.Type) -> Intent? { nil }
}
extension CCControlCenter {
    // Use a Swift async entry point so the compiler emits the Tu record.
    // iOS 16 has no configurable Control Center widgets.
    @_silgen_name("$s9WidgetKit13ControlCenterC15currentControlsSayAA0C4InfoVGyYaKFTj")
    public func ccCurrentControls() async throws -> [CCControlInfo] { [] }
}
extension WidgetCenter {
    @_silgen_name("$s9WidgetKit0A6CenterC21currentConfigurationsSayAA0A4InfoVGyYaKFTj")
    public func ccCurrentConfigurations() async throws -> [WidgetInfo] {
        try await withCheckedThrowingContinuation { continuation in
            getCurrentConfigurations { result in continuation.resume(with: result.mapError { $0 as Error }) }
        }
    }
}
extension WidgetInfo {
    public func widgetConfigurationIntent<Intent: CCWidgetConfigurationIntent>(of intentType: Intent.Type) -> Intent? { nil }
}

// The SDK declares PHPickerMode as a resilient struct. Retain the existing
// native picker configuration. Compact presentation is unavailable on 16.
public struct CCPHPickerMode: Equatable, Sendable {
    private let compactPresentation: Bool
    public static var compact: Self { Self(compactPresentation: true) }
    public static let standard = Self(compactPresentation: false)
}
extension PHPickerConfiguration {
    public var g16_mode: CCPHPickerMode {
        get { .standard }
        set {}
    }
}

// Remote start is unavailable on 16. The app can query availability during
// launch. Do not request, register for, or synthesize any push credentials.
@available(iOS 16.1, *)
extension Activity {
    @_silgen_name("$s11ActivityKit0A0C16pushToStartToken10Foundation4DataVSgvgZ")
    public static func ccUnsupportedRemoteStart() -> Data? { nil }
}

import SwiftUI

// The optional camera hardware event modifier does not replace normal
// onscreen controls. iOS 16 has no event to deliver. Keep the closure
// signature as an object parameter and never call it or retain it.
public final class CCCaptureEvent {
    private init() {}
}
extension View {
    public func g16_onCameraCaptureEvent(isEnabled: Bool, action: @escaping (CCCaptureEvent) -> Void) -> some View {
        self
    }
}
