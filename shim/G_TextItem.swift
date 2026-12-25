import UIKit

// UIKit.swiftinterface 4192-4209. The two enums are resilient, including
// the payload cases. Let swiftc emit WC and metadata for both of them.
public enum CCTextItemContent {
    case link(URL)
    case textAttachment(NSTextAttachment)
    case tag(String)
}
public enum CCTextItemPreview {
    case `default`
    case view(UIView)
}

// There is no UITextItem provider in iOS 16. The getter takes no explicit
// arguments and ignores the class receiver in the Swift self register.
@_silgen_name("$sSo10UITextItemC5UIKitE7contentAbCE7ContentOvg")
public func g16TextContent() -> CCTextItemContent { .tag("") }

// The class import is owned by the ObjC back-fill. Return an instance of
// that class when installed. An iOS 16 text view won't consume the preview.
@MainActor
@_silgen_name("$sSo27UITextItemMenuConfigurationC5UIKitE7preview4menuA2bCE7PreviewOSg_So6UIMenuCtcfC")
public func g16TextMenu(preview: CCTextItemPreview?, menu: UIMenu) -> NSObject {
    if case .view(let view)? = preview { return g16NewMenuConfiguration(menu, view) }
    return g16NewMenuConfiguration(menu, nil)
}
@_silgen_name("g16_new_menu_configuration")
private func g16NewMenuConfiguration(_ menu: UIMenu, _ preview: UIView?) -> NSObject
