#if targetEnvironment(simulator)
import UIKit

// Call the Swift initializer shim and inspect its ObjC result without
// referencing the iOS 17 class directly in the iOS 16 simulator.
@MainActor @_cdecl("cc_selftest_textmenu")
public func cc_selftest_textmenu() {
    let log = CCRoundLog("textmenu")
    let menuGetter = NSSelectorFromString("menu")
    let previewGetter = NSSelectorFromString("preview")
    func matches(_ configuration: NSObject, _ selector: Selector, _ expected: AnyObject?) -> Bool {
        guard configuration.responds(to: selector) else { return false }
        return configuration.perform(selector)?.takeUnretainedValue() === expected
    }

    weak var heldMenu: UIMenu?
    weak var heldView: UIView?
    weak var heldConfiguration: NSObject?
    autoreleasepool {
        let configuration: NSObject = autoreleasepool {
            let menu = UIMenu(title: "Custom", children: [UIAction(title: "Item") { _ in }])
            let view = UIView(frame: CGRect(x: 0, y: 0, width: 50, height: 20))
            heldMenu = menu
            heldView = view
            let result = g16TextMenu(preview: .view(view), menu: menu)
            heldConfiguration = result
            let name = NSStringFromClass(type(of: result))
            log.check(name == "UITextItemMenuConfiguration"
                      && result.responds(to: menuGetter) && result.responds(to: previewGetter),
                      "class", "UITextItemMenuConfiguration with both getters", name)
            log.check(matches(result, menuGetter, menu), "menu", "same UIMenu", "object identity")
            log.check(matches(result, previewGetter, view), "view", "same UIView", "object identity")
            return result
        }
        // Only the configuration should now own the menu and preview.
        log.check(heldMenu != nil && heldView != nil && matches(configuration, menuGetter, heldMenu)
                  && matches(configuration, previewGetter, heldView),
                  "retained", "both objects survive the inner pool",
                  "menu=\(heldMenu != nil) view=\(heldView != nil)")
    }
    log.check(heldConfiguration == nil && heldMenu == nil && heldView == nil,
              "released", "configuration and payloads released",
              "configuration=\(heldConfiguration != nil) menu=\(heldMenu != nil) view=\(heldView != nil)")

    let cases: [(String, CCTextItemPreview?)] = [("nil", nil), ("default", .default)]
    for (name, preview) in cases {
        let menu = UIMenu(title: name, children: [])
        let result = g16TextMenu(preview: preview, menu: menu)
        let rightMenu = matches(result, menuGetter, menu)
        let emptyPreview = matches(result, previewGetter, nil)
        log.check(rightMenu && emptyPreview, name, "same menu and no custom preview",
                  "menu=\(rightMenu) emptyPreview=\(emptyPreview)")
    }
    log.done()
}
#endif
