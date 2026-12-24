import Foundation

// The attribute key is a frozen, uninhabited enum. Its Value is resilient.
// iOS 16 can store the attribute but doesn't schedule by priority.
@frozen public enum CCAnnouncementPriorityAttribute: CodableAttributedStringKey {
    public enum AnnouncementPriority: String, Codable, Sendable {
        case low
        case `default`
        case high
    }
    public typealias Value = AnnouncementPriority
    public static let name = "GPTCompat16.AccessibilityAnnouncementPriority"
}
