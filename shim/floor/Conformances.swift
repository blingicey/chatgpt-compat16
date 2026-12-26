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

#if targetEnvironment(simulator)
@inline(never)
private func ccFloorLess<T: Comparable>(_ a: T, _ b: T) -> Bool { a < b }

@inline(never)
private func ccFloorIntent<T: IntentResult>(_ type: T.Type) -> Bool {
    T.Value.self == Never.self && T.Dialog.self == Never.self &&
    T.Snippet.self == Never.self && T.OpensAppIntent.self == Never.self
}

@_silgen_name("cc_floor_witness_test")
public func ccFloorWitnessTest(_ a: UUID, _ b: UUID) -> Int {
    var bits = 0
    if ccFloorLess(a, b) && !ccFloorLess(b, a) && !ccFloorLess(a, a) { bits |= 1 }
    if ccFloorIntent(Never.self) { bits |= 2 }
    return bits
}
#endif
