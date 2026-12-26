// The current SDK already declares these conformances. Generate Mc and
// witnesses against just the declarations iOS 16 provides, independently
// of all other shims. UUID's canonical string preserves byte ordering.
import Foundation
import AppIntents

extension UUID: Comparable {
    public static func < (lhs: UUID, rhs: UUID) -> Bool {
        lhs.uuidString.utf8.lexicographicallyPrecedes(rhs.uuidString.utf8)
    }
}

extension Never: IntentResult {
    public typealias Dialog = Never
    public typealias OpensAppIntent = Never
    public typealias Snippet = Never
    public typealias Value = Never
    public var value: Never? { switch self {} }
}
