import SwiftUI

// Use 16.1's real OptionSet, including its indirect result convention.
// 16.6.1 has no matching new protocol requirements.
@available(iOS 16.1, *)
extension UIViewRepresentable {
    @MainActor @preconcurrency public static func g16__layoutOptions(_ provider: UIViewType)
        -> _PlatformViewRepresentableLayoutOptions { .init(rawValue: 0) }
}
@available(iOS 16.1, *)
extension UIViewControllerRepresentable {
    @MainActor @preconcurrency public static func g16__layoutOptions(_ provider: UIViewControllerType)
        -> _PlatformViewRepresentableLayoutOptions { .init(rawValue: 0) }
}

public struct CCIsSelectionEnabledTraitKey: _ViewTraitKey {
    public static let defaultValue = true
}

extension Layout {
    // iOS 16 drives Layout directly. If a client calls the new default
    // explicitly, return valid empty outputs without fabricating graph data.
    public static func g16__makeLayoutView(root: _GraphValue<Self>, inputs: _ViewInputs,
        body: (_Graph, _ViewInputs) -> _ViewListOutputs) -> _ViewOutputs {
        EmptyView._makeView(view: unsafeBitCast(root, to: _GraphValue<EmptyView>.self), inputs: inputs)
    }
}
