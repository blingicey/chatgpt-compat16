import UIKit

// No zoom on 16. The ObjC team owns the class symbols and transition
// property. Neither provider is called with an invented context.
@_silgen_name("$sSo23UIZoomTransitionOptionsC5UIKitE21alignmentRectProviderSo6CGRectVSgSo0ab9AlignmentF7ContextCcSgvs")
public func g16ZoomAlignment(_ provider: __owned ((NSObject) -> CGRect?)?) {}

@_silgen_name("$sSo26UIViewControllerTransitionC5UIKitE4zoom7options18sourceViewProviderABXDSo06UIZoomC7OptionsCSg_So0A0CSgSo0jc6SourcehI7ContextCctFZ")
public func g16Zoom(options: NSObject?, sourceViewProvider: @escaping (NSObject) -> UIView?) -> NSObject {
    g16NewTransition()
}
@_silgen_name("g16_new_transition")
private func g16NewTransition() -> NSObject
