// StoreKit and AppIntents additions in iOS 16.4. These Swift types are
// resilient, including the sequence. Bind their metadata, conformances
// and methods together so native and stand-in values cannot mix.
import AppIntents
import StoreKit

public struct CCPurchaseIntent: Equatable, Identifiable, Sendable {
    public let product: Product
    public var id: String { product.id }
    public var offer: Product.SubscriptionOffer? { nil }

    // Earlier StoreKit has no source for these events. End cleanly without
    // starting a store request or creating any product or transaction.
    public struct PurchaseIntents: AsyncSequence {
        public typealias Element = CCPurchaseIntent
        public struct AsyncIterator: AsyncIteratorProtocol {
            public mutating func next() async -> CCPurchaseIntent? { nil }
        }
        public func makeAsyncIterator() -> AsyncIterator { AsyncIterator() }
    }
    public static var intents: PurchaseIntents { PurchaseIntents() }
}

extension StoreKit.Message.Reason {
    // Only for local comparison. g16_winBackOffer already uses Int.max.
    public static var g16_billingIssue: Self { Self(rawValue: Int.max - 1) }
}

public protocol CCForegroundContinuableIntent: AppIntent {}

extension CCForegroundContinuableIntent {
    // The system did not offer a foreground handoff. Never execute the
    // continuation as if the user had granted one.
    public func requestToContinueInForeground<ResultValue: Sendable>(
        _ dialog: IntentDialog?, continuation: @MainActor () async throws -> ResultValue
    ) async throws -> ResultValue {
        throw CancellationError()
    }
}

@_silgen_name("cc_named_failure")
private func ccNamedFailure(_ name: UnsafePointer<UInt8>) -> Never

func ccFatalAPI(_ name: StaticString) -> Never {
    ccNamedFailure(name.utf8Start)
}

// The SDK's serialized getters call init(unit:value:), absent before
// iOS 16.4. Earlier StoreKit exposes no public initializer, decoding
// conformance, or parser returning this type. Check the actual field
// types, order, offsets and layout before using the two-field value.
extension Product.SubscriptionPeriod {
    static func ccVerifiedPeriod(_ unit: Unit, _ value: Int) -> Self? {
        let fields = ccObservedFields(Self.self)
        func make<A, B>(_ first: A, _ second: B) -> Self? {
            let mask = MemoryLayout<B>.alignment - 1
            let offset = (MemoryLayout<A>.size + mask) & ~mask
            guard fields.count == 2,
                  fields[0].1 == 0, fields[0].2 == A.self,
                  fields[1].1 == offset, fields[1].2 == B.self,
                  MemoryLayout<(A, B)>.size == MemoryLayout<Self>.size,
                  MemoryLayout<(A, B)>.stride == MemoryLayout<Self>.stride,
                  MemoryLayout<(A, B)>.alignment == MemoryLayout<Self>.alignment else { return nil }
            return unsafeBitCast((first, second), to: Self.self)
        }
        return make(unit, value) ?? make(value, unit)
    }

    static func ccOS16Period(_ unit: Unit, _ value: Int, caller: StaticString = #function) -> Self {
        guard let period = ccVerifiedPeriod(unit, value) else {
            // The getter ABI requires an initialized, nonoptional value.
            ccCompatLog("Unsupported StoreKit.SubscriptionPeriod layout")
            ccFatalAPI(caller)
        }
        return period
    }
}
