import PencilKit
import UIKit

// The shared Swift base and the allocating inking entry live in ClaudeExtras.
// Keep a single Objective-C name for each item across all three profiles.
@objc(PKToolPickerEraserItem)
public final class CCPickerEraserItem: CCPickerItem {
    private let eraser: PKEraserTool
    init(_ eraser: PKEraserTool, identifier: String?) {
        self.eraser = eraser
        super.init(identifier ?? "PKToolPickerEraserItem")
    }
    @objc var eraserTool: AnyObject { eraser as AnyObject }
    @objc var tool: AnyObject { eraserTool }
    @MainActor @objc(ccSelectOnPicker:)
    func apply(to picker: PKToolPicker) { picker.selectedTool = eraser }
}

@objc(PKToolPickerLassoItem)
public final class CCPickerLassoItem: CCPickerItem {
    private let lasso = PKLassoTool()
    @objc var lassoTool: AnyObject { lasso as AnyObject }
    @objc var tool: AnyObject { lassoTool }
    @MainActor @objc(ccSelectOnPicker:)
    func apply(to picker: PKToolPicker) { picker.selectedTool = lasso }
}

// Retain JOB F's Swift-callable factory ABI and native tool objects.
@_silgen_name("cc16_new_pencil_item")
public func cc16NewPencilItem(_ nativeTool: AnyObject, _ identifier: NSString?) -> NSObject {
    if let pen = nativeTool as? PKInkingTool {
        return CCPickerInkingItem(pen: pen, identifier: identifier as String?)
    }
    if let eraser = nativeTool as? PKEraserTool {
        return CCPickerEraserItem(eraser, identifier: identifier as String?)
    }
    return CCPickerLassoItem()
}

@_silgen_name("$sSo22PKToolPickerEraserItemC9PencilKitE4typeAbC12PKEraserToolV0C4TypeO_tcfC")
public func cc16EraserItem(type: PKEraserTool.EraserType) -> NSObject {
    cc16NewPencilItem(PKEraserTool(type) as AnyObject, nil)
}

#if targetEnvironment(simulator)
@_cdecl("cc_selftest_pencil342_probe")
public func cc16TestPickerItems() -> Int32 {
    var mask: Int32 = 0
    let ink: NSObject = CCPickerInkingItem.ccAllocate(type: .pen, color: .red, width: 2, identifier: "probe")
    if NSStringFromClass(type(of: ink)) == "PKToolPickerInkingItem",
       ink.value(forKey: "identifier") as? String == "probe",
       let native = ink.value(forKey: "inkingTool") as? PKInkingTool,
       native.inkType == .pen, native.color.isEqual(UIColor.red), native.width == 2 {
        mask |= 1
    }
    let eraser = cc16EraserItem(type: .vector)
    if NSStringFromClass(type(of: eraser)) == "PKToolPickerEraserItem",
       let native = eraser.value(forKey: "eraserTool") as? PKEraserTool,
       native.eraserType == .vector {
        mask |= 2
    }
    return mask
}
#endif
