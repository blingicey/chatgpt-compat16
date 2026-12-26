import AppIntents
import PencilKit
import StoreKit
import SwiftUI
import WidgetKit

// The iOS 16 modifier opens Apple's subscription manager without preselecting
// a group. Keep the original presentation binding and native dismissal.
extension View {
    public func g16_manageSubscriptionsSheet(isPresented: Binding<Bool>, subscriptionGroupID: String) -> some View {
        manageSubscriptionsSheet(isPresented: isPresented)
    }
}

extension EnvironmentValues {
    public struct g16_ShowsWidgetBackgroundKey: EnvironmentKey {
        public static var defaultValue: Bool { true }
    }
}

public struct CCWidgetAccentedRenderingMode {
    private let desaturate: Bool
    public static var desaturated: Self { Self(desaturate: true) }
    public static var fullColor: Self { Self(desaturate: false) }
}

extension Image {
    // iOS 16 has no accented widget host. Retain the original pixels.
    public func g16_widgetAccentedRenderingMode(_ mode: CCWidgetAccentedRenderingMode?) -> some View { self }
}

// Widget extensions are excluded from the package. The containing app
// still has a conformance with resilient witnesses for this protocol.
public struct CCAppIntentRecommendation<Intent: CCWidgetConfigurationIntent> {}
public struct CCWidgetRelevance<Intent: CCWidgetConfigurationIntent> {}
public protocol CCAppIntentTimelineProvider {
    associatedtype Entry: TimelineEntry
    associatedtype Intent: CCWidgetConfigurationIntent
    func placeholder(in context: TimelineProviderContext) -> Entry
    func recommendations() -> [CCAppIntentRecommendation<Intent>]
    func snapshot(for configuration: Intent, in context: TimelineProviderContext) async -> Entry
    func timeline(for configuration: Intent, in context: TimelineProviderContext) async -> Timeline<Entry>
    func relevance() async -> CCWidgetRelevance<Intent>
}
extension CCAppIntentTimelineProvider {
    public func recommendations() -> [CCAppIntentRecommendation<Intent>] { [] }
    public func relevance() async -> CCWidgetRelevance<Intent> { .init() }
}

// Immutable item records keep the identifiers used by the drawing toolbar.
// The system still owns the actual tool palette on 16.
@objc(PKToolPickerItem)
public class CCPickerItem: NSObject, NSCopying {
    @objc public let identifier: String
    init(_ identifier: String) {
        self.identifier = identifier
        super.init()
    }
    public func copy(with zone: NSZone? = nil) -> Any { self }
}

@objc(PKToolPickerInkingItem)
public final class CCPickerInkingItem: CCPickerItem {
    let pen: PKInkingTool
    public init(type: PKInkingTool.InkType, color: UIColor?, width: CGFloat?, identifier: String?) {
        pen = PKInkingTool(type, color: color ?? .black, width: width ?? 3)
        super.init(identifier ?? type.rawValue)
    }
    @MainActor @objc(ccSelectOnPicker:)
    func apply(to picker: PKToolPicker) { picker.selectedTool = pen }
}

// Retain the pre-merge extension's public getter and property descriptor.
// The 16.2 alias continues to target CCPurchaseIntent.offer.
@available(iOS 16.4, *)
extension PurchaseIntent {
    public var g16_offer: Product.SubscriptionOffer? { nil }
}
