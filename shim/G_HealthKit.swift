import HealthKit

// The client only uses Results.Iterator via AsyncIteratorProtocol. Its
// Element is the SDK class, not an invented scalar or sample. Terminate
// immediately, without opening a query or prompting for access.
public struct CCECGDescriptor {
    public init(_ sample: HKElectrocardiogram) {}
    public func results(for store: HKHealthStore) -> Results { Results() }
    public struct Results: AsyncSequence {
        public typealias Element = HKElectrocardiogram.VoltageMeasurement
        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async throws -> HKElectrocardiogram.VoltageMeasurement? { nil }
        }
        public func makeAsyncIterator() -> Iterator { Iterator() }
    }
}

// Class references and nullable class references use one pointer. All
// quantity identifiers imported by this app exist in HealthKit.tbd 16.5.
// Never substitute an unrelated measurement for an unknown identifier.
@_silgen_name("$sSo14HKQuantityTypeC9HealthKitEyABSo0aB10IdentifieracfC")
public func g16QuantityType(_ identifier: HKQuantityTypeIdentifier) -> HKQuantityType? {
    HKObjectType.quantityType(forIdentifier: identifier)
}
