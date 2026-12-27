import SwiftUI
import UIKit

// The app gets a consistent set of resilient metadata and values on all 16.x
// versions. Pass only integer modes and iOS 16.0 types to the native helpers.
public struct CCScrollBounceBehavior: Sendable {
    let mode: UInt8
    public static var automatic: Self { Self(mode: 0) }
    public static var always: Self { Self(mode: 1) }
    public static var basedOnSize: Self { Self(mode: 2) }
}

public struct CCMenuActionDismissBehavior: Sendable, Equatable {
    let mode: UInt8
    public static var automatic: Self { Self(mode: 0) }
    public static var enabled: Self { Self(mode: 1) }
    public static var disabled: Self { Self(mode: 2) }
}

public struct CCPresentationAdaptation: Sendable {
    let mode: UInt8
    public static var automatic: Self { Self(mode: 0) }
    public static var none: Self { Self(mode: 1) }
    public static var popover: Self { Self(mode: 2) }
    public static var fullScreenCover: Self { Self(mode: 3) }
    public static var sheet: Self { Self(mode: 4) }
}

public struct CCPresentationContentInteraction: Sendable, Equatable {
    let mode: UInt8
    public static var automatic: Self { Self(mode: 0) }
    public static var resizes: Self { Self(mode: 1) }
    public static var scrolls: Self { Self(mode: 2) }
}

public struct CCPresentationBackgroundInteraction: Sendable {
    let mode: UInt8
    let detent: PresentationDetent?
    public static var automatic: Self { Self(mode: 0, detent: nil) }
    public static var enabled: Self { Self(mode: 1, detent: nil) }
    public static var disabled: Self { Self(mode: 2, detent: nil) }
    public static func enabled(upThrough detent: PresentationDetent) -> Self {
        Self(mode: 1, detent: detent)
    }
}

@_silgen_name("cc16_host_regions")
@MainActor private func cc16HostRegions<C: View>(_ host: UIHostingController<C>, _ regions: SafeAreaRegions)
@_silgen_name("cc16_sheet_background")
private func cc16SheetBackground<V: View, S: ShapeStyle>(_ view: V, _ style: S) -> AnyView
@_silgen_name("cc16_sheet_corner")
private func cc16SheetCorner<V: View>(_ view: V, _ radius: CGFloat?) -> AnyView
@_silgen_name("cc16_sheet_content")
private func cc16SheetContent<V: View>(_ view: V, _ mode: UInt8) -> AnyView
@_silgen_name("cc16_sheet_interaction")
private func cc16SheetInteraction<V: View>(_ view: V, _ mode: UInt8, _ detent: PresentationDetent?) -> AnyView
@_silgen_name("cc16_sheet_adaptation")
private func cc16SheetAdaptation<V: View>(_ view: V, _ h: UInt8, _ v: UInt8) -> AnyView
@_silgen_name("cc16_menu_dismiss")
private func cc16MenuDismiss<V: View>(_ view: V, _ mode: UInt8) -> AnyView
@_silgen_name("cc16_bounce")
private func cc16Bounce<V: View>(_ view: V, _ mode: UInt8, _ axes: Axis.Set) -> AnyView

extension ButtonBorderShape {
    // A capsule draws a circle on a square button.
    public static var g16_circle: Self { .capsule }
}

extension UIHostingController {
    public var g16_safeAreaRegions: SafeAreaRegions {
        get {
            if #available(iOS 16.4, *) { return safeAreaRegions }
            return _disableSafeArea ? [] : .all
        }
        set { cc16HostRegions(self, newValue) }
    }
}

extension View {
    public nonisolated func g16_presentationBackground<S: ShapeStyle>(_ style: S) -> some View {
        cc16SheetBackground(self, style)
    }
    public nonisolated func g16_presentationCornerRadius(_ radius: CGFloat?) -> some View {
        if #available(iOS 16.4, *) { return cc16SheetCorner(self, radius) }
        return AnyView(background(CCSheet16(.corner(radius))))
    }
    public nonisolated func g16_presentationContentInteraction(_ behavior: CCPresentationContentInteraction) -> some View {
        if #available(iOS 16.4, *) { return cc16SheetContent(self, behavior.mode) }
        return AnyView(background(CCSheet16(.content(behavior.mode))))
    }
    public nonisolated func g16_presentationBackgroundInteraction(_ interaction: CCPresentationBackgroundInteraction) -> some View {
        if #available(iOS 16.4, *) { return cc16SheetInteraction(self, interaction.mode, interaction.detent) }
        return AnyView(background(CCSheet16(.background(interaction.mode, interaction.detent))))
    }
    public nonisolated func g16_presentationCompactAdaptation(_ adaptation: CCPresentationAdaptation) -> some View {
        cc16SheetAdaptation(self, adaptation.mode, adaptation.mode)
    }
    public nonisolated func g16_presentationCompactAdaptation(horizontal h: CCPresentationAdaptation,
                                                              vertical v: CCPresentationAdaptation) -> some View {
        cc16SheetAdaptation(self, h.mode, v.mode)
    }
    public nonisolated func g16_menuActionDismissBehavior(_ behavior: CCMenuActionDismissBehavior) -> some View {
        cc16MenuDismiss(self, behavior.mode)
    }
    public nonisolated func g16_scrollBounceBehavior(_ behavior: CCScrollBounceBehavior, axes: Axis.Set) -> some View {
        if #available(iOS 16.4, *) { return cc16Bounce(self, behavior.mode, axes) }
        // Keep the same wrapped type across policy changes. Replacing the
        // AnyView subtree would discard the grid, its selection and position.
        return AnyView(modifier(CCLegacyBounce(always: behavior.mode == 1,
                                              axes: behavior.mode == 0 ? [] : axes)))
    }
}

// UIKit already bounces when content exceeds the viewport. Restore just
// the axes this modifier changed when the view is detached or reused.
struct CCLegacyBounce: ViewModifier {
    let always: Bool
    let axes: Axis.Set
    final class Box {
        private weak var owner: UIScrollView?
        private var original = (false, false)
        private var touched: Axis.Set = []

        func restore(_ s: UIScrollView) {
            guard owner === s else { return }
            owner = nil
            if touched.contains(.horizontal) { s.alwaysBounceHorizontal = original.0 }
            if touched.contains(.vertical) { s.alwaysBounceVertical = original.1 }
            touched = []
        }

        func apply(_ s: UIScrollView, always: Bool, axes: Axis.Set) {
            // The coordinator holds a weak scroll view. Its previous owner
            // may already have vanished by the time detach runs.
            if owner !== s || touched != axes {
                if let previous = owner { restore(previous) }
                guard !axes.isEmpty else { return }
                owner = s
                original = (s.alwaysBounceHorizontal, s.alwaysBounceVertical)
                touched = axes
            }
            if axes.contains(.horizontal), s.alwaysBounceHorizontal != always { s.alwaysBounceHorizontal = always }
            if axes.contains(.vertical), s.alwaysBounceVertical != always { s.alwaysBounceVertical = always }
        }
    }
    @State private var box = Box()
    nonisolated init(always: Bool, axes: Axis.Set) { self.always = always; self.axes = axes }
    func body(content: Content) -> some View {
        let b = box, always = self.always, axes = self.axes
        return content.background {
            if !axes.isEmpty {
                CCScrollProbe { hook in
                    hook.onUpdate.append { b.apply($0, always: always, axes: axes) }
                    hook.onDetach.append { b.restore($0) }
                }
            }
        }
    }
}
