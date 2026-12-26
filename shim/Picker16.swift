import PencilKit
import UIKit

// Both original allocating initializers receive a class metatype in x20.
// As in G_TextItem, the concrete stand-in class is chosen by the ObjC helper.
@_silgen_name("cc16_new_pencil_item")
private func cc16NewPencilItem(_ nativeTool: AnyObject, _ identifier: NSString?) -> NSObject

@_silgen_name("$sSo22PKToolPickerInkingItemC9PencilKitE4type5color5width10identifierAbC12PKInkingToolV7InkTypeO_So7UIColorCSg12CoreGraphics7CGFloatVSgSSSgtcfC")
public func cc16InkingItem(type: PKInkingTool.InkType, color: UIColor?, width: CGFloat?,
                           identifier: String?) -> NSObject {
    let native = PKInkingTool(type, color: color ?? .black, width: width)
    return cc16NewPencilItem(native as AnyObject, (identifier ?? type.rawValue) as NSString)
}

@_silgen_name("$sSo22PKToolPickerEraserItemC9PencilKitE4typeAbC12PKEraserToolV0C4TypeO_tcfC")
public func cc16EraserItem(type: PKEraserTool.EraserType) -> NSObject {
    cc16NewPencilItem(PKEraserTool(type) as AnyObject, nil)
}

#if targetEnvironment(simulator)
@_cdecl("cc_selftest_pencil342_probe")
public func cc16TestPickerItems() -> Int32 {
    var mask: Int32 = 0
    let ink = cc16InkingItem(type: .pen, color: .red, width: 2, identifier: "probe")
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
