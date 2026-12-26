import ActivityKit
import AppIntents
import CoreLocation
import Foundation
import HealthKit
import ImageIO
import SwiftUI

// Both producers in this profile feed a generic AsyncSequence consumer.
// Use one type, descriptor and witness for both. A zeroed instance of the
// system's opaque PushTokenUpdates would not be a valid Swift value.
@available(iOS 16.1, *)
public struct CCLiveUpdates<Attributes: ActivityAttributes>: AsyncSequence {
    public typealias Element = Data
    public struct Iterator: AsyncIteratorProtocol {
        public mutating func next() async -> Data? { nil }
    }
    public func makeAsyncIterator() -> Iterator { Iterator() }
}

@available(iOS 16.1, *)
extension Activity {
    @_silgen_name("$s11ActivityKit0A0C23pushToStartTokenUpdatesAC04PushfG0Vyx_GvgZ")
    public static func ccRemoteStartUpdates() -> CCLiveUpdates<Attributes> { CCLiveUpdates() }

    @_silgen_name("$s11ActivityKit0A0C16pushTokenUpdatesAC04PushdE0Vyx_GvgTj")
    public func ccActivityUpdates() -> CCLiveUpdates<Attributes> { CCLiveUpdates() }
}

// The package omits widget extensions. A preview constructed in the main
// process can still render labels and state without dispatching any intent.
extension Button {
    public init<I: AppIntent>(g16_intent intent: I, @ViewBuilder label: () -> Label) {
        self.init(action: {}, label: label)
    }
}

extension Toggle {
    public init<I: AppIntent>(isOn: Bool, g16_intent intent: I, @ViewBuilder label: () -> Label) {
        self.init(isOn: .constant(isOn), label: label)
    }
}

extension View {
    public func g16_accessibilityAction<I: AppIntent>(_ kind: AccessibilityActionKind,
        intent: I) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
        accessibilityAction(kind) {}
    }
}

// The app's Vision requests produce text observations. Preserve the complete
// value, enum, conformance and async signatures even for an empty OCR result.
public protocol CCVisionImageProcessingRequest {
    associatedtype Result
    static var emptyResult: Result { get }
}

extension CCVisionImageProcessingRequest {
    public func perform(on image: CGImage, orientation: CGImagePropertyOrientation?) async throws -> Result {
        Self.emptyResult
    }
}

public struct CCVisionRecognizeTextRequest: CCVisionImageProcessingRequest {
    public enum Revision { case first }
    public init(_ revision: Revision?) {}
    public var minimumTextHeightFraction: Float = 0
    public var usesLanguageCorrection: Bool = false
    public var automaticallyDetectsLanguage: Bool = false
    public static var emptyResult: [CCVisionRecognizedTextObservation] { [] }
}

public enum CCVisionCoordinateOrigin { case lowerLeft, upperLeft }

public struct CCVisionNormalizedPoint {
    private let point = CGPoint.zero
    public func toImageCoordinates(_ size: CGSize, origin: CCVisionCoordinateOrigin) -> CGPoint {
        CGPoint(x: point.x * size.width,
                y: (origin == .upperLeft ? 1 - point.y : point.y) * size.height)
    }
}

public struct CCVisionNormalizedRect {
    private let rect = CGRect.zero
    public func toImageCoordinates(_ size: CGSize, origin: CCVisionCoordinateOrigin) -> CGRect {
        CGRect(x: rect.minX * size.width,
               y: (origin == .upperLeft ? 1 - rect.maxY : rect.minY) * size.height,
               width: rect.width * size.width, height: rect.height * size.height)
    }
}

public protocol CCVisionQuadrilateralProviding {}
extension CCVisionQuadrilateralProviding {
    public var boundingBox: CCVisionNormalizedRect { CCVisionNormalizedRect() }
}

public struct CCVisionRecognizedTextObservation: CCVisionQuadrilateralProviding {
    public var topLeft: CCVisionNormalizedPoint { CCVisionNormalizedPoint() }
    public var bottomLeft: CCVisionNormalizedPoint { CCVisionNormalizedPoint() }
    public var bottomRight: CCVisionNormalizedPoint { CCVisionNormalizedPoint() }
    public func topCandidates(_ maxCandidateCount: Int) -> [CCVisionRecognizedText] { [] }
}

public struct CCVisionRecognizedText {
    public var string: String { "" }
}

// Older simulators ship a libswiftHealthKit overlay. Its presence in the
// simulator does not establish the install name on the device. Keep the
// query types and HKAsyncQuery witnesses local as a unit. Never prompt for
// access, return samples or invent measurements.
extension HKHealthStore {
    public func g16_requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws {
        throw CocoaError(.featureUnsupported)
    }
}

// The only observed input is HKCategoryTypeIdentifierSleepAnalysis.
@_silgen_name("$sSo14HKCategoryTypeC9HealthKitEyABSo0aB10IdentifieracfC")
public func ccMediaCategory(_ identifier: HKCategoryTypeIdentifier) -> HKCategoryType? {
    HKObjectType.categoryType(forIdentifier: identifier)
}

public protocol CCHKAsyncQuery {
    associatedtype Output
    func result(for store: HKHealthStore) async throws -> Output
}

public struct CCHKSamplePredicate<Sample: HKSample> {
    public static func workoutRoute(_ predicate: NSPredicate?) -> CCHKSamplePredicate<HKWorkoutRoute> {
        CCHKSamplePredicate<HKWorkoutRoute>()
    }
    public static func quantitySample(type: HKQuantityType, predicate: NSPredicate?) -> CCHKSamplePredicate<HKQuantitySample> {
        CCHKSamplePredicate<HKQuantitySample>()
    }
    public static func sample(type: HKSampleType, predicate: NSPredicate?) -> CCHKSamplePredicate<HKSample> {
        CCHKSamplePredicate<HKSample>()
    }
}

public struct CCHKSampleQueryDescriptor<Sample: HKSample>: CCHKAsyncQuery {
    public init(predicates: [CCHKSamplePredicate<Sample>], sortDescriptors: [SortDescriptor<Sample>], limit: Int?) {}
    public func result(for store: HKHealthStore) async throws -> [Sample] { [] }
}

public struct CCHKStatisticsQueryDescriptor: CCHKAsyncQuery {
    public init(predicate: CCHKSamplePredicate<HKQuantitySample>, options: HKStatisticsOptions) {}
    public func result(for store: HKHealthStore) async throws -> HKStatistics? {
        throw CocoaError(.featureUnsupported)
    }
}

public struct CCHKStatisticsCollectionQueryDescriptor: CCHKAsyncQuery {
    public init(predicate: CCHKSamplePredicate<HKQuantitySample>, options: HKStatisticsOptions,
                anchorDate: Date, intervalComponents: DateComponents) {}
    public func result(for store: HKHealthStore) async throws -> HKStatisticsCollection {
        throw CocoaError(.featureUnsupported)
    }
}

public struct CCHKWorkoutRouteQueryDescriptor {
    public init(_ route: HKWorkoutRoute) {}
    public func results(for store: HKHealthStore) -> Results { Results() }
    public struct Results: AsyncSequence {
        public typealias Element = CLLocation
        public struct Iterator: AsyncIteratorProtocol {
            public mutating func next() async throws -> CLLocation? { nil }
        }
        public func makeAsyncIterator() -> Iterator { Iterator() }
    }
}
