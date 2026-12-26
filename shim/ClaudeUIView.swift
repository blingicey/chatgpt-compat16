import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct ClaudeLabelsVisibility: EnvironmentKey {
    static let defaultValue: Visibility = .automatic
}
private struct ClaudeSceneCapture: EnvironmentKey {
    static var defaultValue: Bool {
        // A body may run on the render thread. Avoid UIKit off the main
        // thread, and avoid exposing capture-sensitive content in doubt.
        guard Thread.isMainThread else { return true }
        return MainActor.assumeIsolated { UIScreen.main.isCaptured }
    }
}

extension EnvironmentValues {
    public var labelsVisibility: Visibility {
        get { self[ClaudeLabelsVisibility.self] }
        set { self[ClaudeLabelsVisibility.self] = newValue }
    }
    public var isSceneCaptured: Bool {
        get { self[ClaudeSceneCapture.self] }
        set { self[ClaudeSceneCapture.self] = newValue }
    }
}

extension RedactionReasons {
    public static var invalidated: Self { .placeholder }
}

public struct CCHighlightHoverEffect: CCCustomHoverEffect {
    public init() {}
}
extension CCCustomHoverEffect where Self == CCHighlightHoverEffect {
    public static var highlight: Self { .init() }
}

public struct CCPaletteControlGroupStyle: ControlGroupStyle {
    nonisolated public init() {}
    @MainActor public func makeBody(configuration: Configuration) -> some View {
        AutomaticControlGroupStyle.automatic.makeBody(configuration: configuration)
    }
}

public struct CCButtonRepeatBehavior: Hashable, Sendable {
    public static let disabled = Self()
}

public struct CCSearchPresentationToolbarBehavior {
    let avoidHiding: Bool
    public static var automatic: Self { Self(avoidHiding: false) }
    public static var avoidHidingContent: Self { Self(avoidHiding: true) }
}

extension View {
    // Both SDK overloads are inlinable. The concrete trait/environment
    // modifier sequence is part of the layout expected by the caller.
    public func listSectionSpacing(_ spacing: CGFloat) -> some View {
        listSectionSpacing(CCListSectionSpacing.custom(spacing))
    }

    public func simultaneousGesture<T: Gesture>(_ gesture: T, name: String, isEnabled: Bool) -> some View {
        simultaneousGesture(gesture, including: isEnabled ? .all : .subviews)
    }

    public func scrollIndicatorsFlash<T: Equatable>(trigger value: T) -> some View {
        modifier(ClaudeScrollFlash(trigger: value))
    }

    // The only requested repeat mode is disabled, already the iOS 16
    // button behavior. Toolbar placement and invalidation remain native.
    public func buttonRepeatBehavior(_ behavior: CCButtonRepeatBehavior) -> some View { self }
    public func searchPresentationToolbarBehavior(_ behavior: CCSearchPresentationToolbarBehavior) -> some View { self }
    public func invalidatableContent(_ invalidatable: Bool) -> some View { self }
}

private struct ClaudeScrollFlash<T: Equatable>: ViewModifier {
    let trigger: T
    final class Target { weak var view: UIScrollView? }
    @State private var target = Target()

    func body(content: Content) -> some View {
        let target = target
        return content.background(CCScrollProbe { hook in
            target.view = hook.scrollView
            hook.onAttach.append { target.view = $0 }
            hook.onDetach.append { view in
                if target.view === view { target.view = nil }
            }
        })
        .onChange(of: trigger, perform: { _ in target.view?.flashScrollIndicators() })
    }
}

// iOS 16's SwiftUI importer has no cancellation callback. Use the system
// document picker delegate, with delivery on dismissal so swiping away
// the sheet is treated exactly like pressing Cancel.
private struct ClaudeDocuments: UIViewControllerRepresentable {
    let types: [UTType]
    let multiple: Bool
    let finish: ([URL]?) -> Void

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        var finish: ([URL]?) -> Void
        init(_ finish: @escaping ([URL]?) -> Void) { self.finish = finish }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            finish(urls)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            finish(nil)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.allowsMultipleSelection = multiple
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {
        context.coordinator.finish = finish
    }
}

private struct ClaudeImport: ViewModifier {
    @Binding var presented: Bool
    let types: [UTType]
    let multiple: Bool
    let completion: (Result<[URL], Error>) -> Void
    let cancellation: () -> Void
    @State private var picked: [URL]? = nil

    func body(content: Content) -> some View {
        content.sheet(isPresented: $presented, onDismiss: {
            if let urls = picked {
                picked = nil
                completion(.success(urls))
            } else {
                cancellation()
            }
        }) {
            ClaudeDocuments(types: types, multiple: multiple) { urls in
                picked = urls
                presented = false
            }
        }
    }
}

extension View {
    public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType],
                             allowsMultipleSelection: Bool,
                             onCompletion: @escaping (Result<[URL], Error>) -> Void,
                             onCancellation: @escaping () -> Void) -> some View {
        modifier(ClaudeImport(presented: isPresented, types: allowedContentTypes,
                              multiple: allowsMultipleSelection, completion: onCompletion,
                              cancellation: onCancellation))
    }
}
