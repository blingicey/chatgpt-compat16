import AppIntents
import PencilKit
import SwiftUI
import WidgetKit

@_silgen_name("cc16_subscription_sheet")
private func cc16SubscriptionSheet<V: View>(_ view: V, _ presented: Binding<Bool>) -> AnyView

// The iOS 16 modifier opens Apple's subscription manager without preselecting
// a group. Keep the original presentation binding and native dismissal.
extension View {
    public func g16_manageSubscriptionsSheet(isPresented: Binding<Bool>, subscriptionGroupID: String) -> some View {
        cc16SubscriptionSheet(self, isPresented)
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
    public override init() {
        identifier = NSStringFromClass(Self.self)
        super.init()
    }
    init(_ identifier: String) {
        self.identifier = identifier
        super.init()
    }
    public func copy(with zone: NSZone? = nil) -> Any { self }
}

@objc(PKToolPickerInkingItem)
public final class CCPickerInkingItem: CCPickerItem {
    let pen: PKInkingTool
    @objc var inkingTool: AnyObject { pen as AnyObject }
    @objc var tool: AnyObject { inkingTool }
    init(pen: PKInkingTool, identifier: String?) {
        self.pen = pen
        super.init(identifier ?? pen.inkType.rawValue)
    }
    public init(type: PKInkingTool.InkType, color: UIColor?, width: CGFloat?, identifier: String?) {
        pen = PKInkingTool(type, color: color ?? .black, width: width ?? 3)
        super.init(identifier ?? type.rawValue)
    }
    // MAIN +0x259eae8 passes class metadata in x20. Matching the SDK
    // initializer by its printed name picked our *initializing* entry
    // (tcfc), which expects an allocated object. Always allocate here.
    @inline(never)
    @_silgen_name("$sSo22PKToolPickerInkingItemC9PencilKitE4type5color5width10identifierAbC12PKInkingToolV7InkTypeO_So7UIColorCSg12CoreGraphics7CGFloatVSgSSSgtcfC")
    public static func ccAllocate(type: PKInkingTool.InkType, color: UIColor?, width: CGFloat?,
                                  identifier: String?) -> CCPickerInkingItem {
        CCPickerInkingItem(type: type, color: color, width: width, identifier: identifier)
    }
    @MainActor @objc(ccSelectOnPicker:)
    func apply(to picker: PKToolPicker) { picker.selectedTool = pen }
    #if targetEnvironment(simulator)
    @MainActor @objc(ccSelectionMatches:)
    func matches(_ picker: PKToolPicker) -> Bool {
        guard let chosen = picker.selectedTool as? PKInkingTool else { return false }
        return chosen.inkType == pen.inkType && abs(chosen.width - pen.width) < 0.01
    }
    #endif
}
