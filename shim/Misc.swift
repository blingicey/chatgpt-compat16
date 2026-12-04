// Small framework back-fills.
import Foundation

// MARK: - WidgetKit.ControlCenter (iOS 18)  (aliased: WidgetKit.ControlCenter -> GPTCompat16.CCControlCenter)
// iOS 16 has no Control Center widgets: reloads are no-ops.
public class CCControlCenter {
    public static let shared = CCControlCenter()
    init() {}
    public func reloadAllControls() {}
    public func reloadControls(ofKind kind: String) {}
}
