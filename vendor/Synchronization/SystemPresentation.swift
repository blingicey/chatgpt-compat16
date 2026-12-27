import SwiftUI

// These calls must be in an image that does not export aliases for their
// targets. Otherwise ld can bind a native call back to its own shim.
// Keep weak 16.4 references behind availability tests in this image too.
@_silgen_name("cc16_host_regions")
@MainActor public func cc16HostRegions<C: View>(_ host: UIHostingController<C>, _ regions: SafeAreaRegions) {
    if #available(iOS 16.4, *) {
        host.safeAreaRegions = regions
    } else {
        host._disableSafeArea = regions.isEmpty
    }
}

@_silgen_name("cc16_sheet_background")
public func cc16SheetBackground<V: View, S: ShapeStyle>(_ view: V, _ style: S) -> AnyView {
    if #available(iOS 16.4, *) { return AnyView(view.presentationBackground(style)) }
    return AnyView(view.background(style))
}

@_silgen_name("cc16_sheet_corner")
public func cc16SheetCorner<V: View>(_ view: V, _ radius: CGFloat?) -> AnyView {
    if #available(iOS 16.4, *) { return AnyView(view.presentationCornerRadius(radius)) }
    return AnyView(view)
}

@_silgen_name("cc16_sheet_content")
public func cc16SheetContent<V: View>(_ view: V, _ mode: UInt8) -> AnyView {
    if #available(iOS 16.4, *) {
        let value: PresentationContentInteraction = mode == 1 ? .resizes : mode == 2 ? .scrolls : .automatic
        return AnyView(view.presentationContentInteraction(value))
    }
    return AnyView(view)
}

@_silgen_name("cc16_sheet_interaction")
public func cc16SheetInteraction<V: View>(_ view: V, _ mode: UInt8, _ detent: PresentationDetent?) -> AnyView {
    if #available(iOS 16.4, *) {
        let value: PresentationBackgroundInteraction
        if let detent { value = .enabled(upThrough: detent) }
        else { value = mode == 1 ? .enabled : mode == 2 ? .disabled : .automatic }
        return AnyView(view.presentationBackgroundInteraction(value))
    }
    return AnyView(view)
}

@available(iOS 16.4, *)
private func adaptation(_ mode: UInt8) -> PresentationAdaptation {
    switch mode {
    case 1: return .none
    case 2: return .popover
    case 3: return .fullScreenCover
    case 4: return .sheet
    default: return .automatic
    }
}

@_silgen_name("cc16_sheet_adaptation")
public func cc16SheetAdaptation<V: View>(_ view: V, _ h: UInt8, _ v: UInt8) -> AnyView {
    if #available(iOS 16.4, *) {
        return AnyView(view.presentationCompactAdaptation(horizontal: adaptation(h), vertical: adaptation(v)))
    }
    return AnyView(view)
}

@_silgen_name("cc16_menu_dismiss")
public func cc16MenuDismiss<V: View>(_ view: V, _ mode: UInt8) -> AnyView {
    if #available(iOS 16.4, *) {
        let value: MenuActionDismissBehavior = mode == 1 ? .enabled : mode == 2 ? .disabled : .automatic
        return AnyView(view.menuActionDismissBehavior(value))
    }
    return AnyView(view)
}

@_silgen_name("cc16_bounce")
public func cc16Bounce<V: View>(_ view: V, _ mode: UInt8, _ axes: Axis.Set) -> AnyView {
    if #available(iOS 16.4, *) {
        let value: ScrollBounceBehavior = mode == 1 ? .always : mode == 2 ? .basedOnSize : .automatic
        return AnyView(view.scrollBounceBehavior(value, axes: axes))
    }
    return AnyView(view)
}

// Importing the StoreKit overlay in GPTCompat16 would also change the
// associated types Swift infers for Never in that module's TabContent.
import StoreKit
@_silgen_name("cc16_subscription_sheet")
public func cc16SubscriptionSheet<V: View>(_ view: V, _ presented: Binding<Bool>) -> AnyView {
    AnyView(view.manageSubscriptionsSheet(isPresented: presented))
}

@_silgen_name("cc_floor_monospace")
public func ccFloorMonospace(_ text: Text, _ active: Bool) -> Text {
    if #available(iOS 16.4, *) { return text.monospaced(active) }
    return active ? text.font(.system(.body, design: .monospaced)) : text
}

// Do not call the original in GPTCompat16: its public symbol aliases
// g16_fontDesign in that image. Preserve the inherited font on 16.0.
@_silgen_name("cc16_font_design")
public func cc16FontDesign<V: View>(_ view: V, _ design: Font.Design?) -> AnyView {
    if #available(iOS 16.1, *) { return AnyView(view.fontDesign(design)) }
    return AnyView(view)
}

// Like the generic overload, preserve the caller's font on 16.0. A body
// font replacement could silently discard its explicit size and weight.
@_silgen_name("cc16_text_font_design")
public func cc16TextFontDesign(_ text: Text, _ design: Font.Design?) -> Text {
    if #available(iOS 16.1, *) { return text.fontDesign(design) }
    return text
}
