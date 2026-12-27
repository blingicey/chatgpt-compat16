import SwiftUI

// The original defaults return an unfrozen OptionSet indirectly (x8).
// Its type and initializer do not exist on 16.0. Only an empty value
// crosses this boundary; use one resilient Int, and keep the previous
// two implementation names as well as their public SDK aliases.
public struct CCEmptyLayoutOptions {
    public let rawValue: Int
}

extension UIViewRepresentable {
    @_silgen_name("$s7SwiftUI19UIViewRepresentableP11GPTCompat16E18g16__layoutOptionsyAA013_PlatformViewd6LayoutH0V0C4TypeQzFZ")
    @MainActor @preconcurrency public static func g16__layoutOptions(_ provider: UIViewType)
        -> CCEmptyLayoutOptions { CCEmptyLayoutOptions(rawValue: 0) }
}
extension UIViewControllerRepresentable {
    @_silgen_name("$s7SwiftUI29UIViewControllerRepresentableP11GPTCompat16E18g16__layoutOptionsyAA013_PlatformViewe6LayoutI0V0cD4TypeQzFZ")
    @MainActor @preconcurrency public static func g16__layoutOptions(_ provider: UIViewControllerType)
        -> CCEmptyLayoutOptions { CCEmptyLayoutOptions(rawValue: 0) }
}

public struct CCIsSelectionEnabledTraitKey: _ViewTraitKey {
    public static let defaultValue = true
}

extension Layout {
    private var ccEmptyLayoutView: EmptyView { EmptyView() }

    // iOS 16 drives Layout directly. If a client calls the new default
    // explicitly, return valid empty outputs without fabricating graph data.
    public static func g16__makeLayoutView(root: _GraphValue<Self>, inputs: _ViewInputs,
        body: (_Graph, _ViewInputs) -> _ViewListOutputs) -> _ViewOutputs {
        EmptyView._makeView(view: root[\.ccEmptyLayoutView], inputs: inputs)
    }
}
