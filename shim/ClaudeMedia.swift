import ActivityKit
import AppIntents
import CoreLocation
import Foundation
import HealthKit
import ImageIO
import Vision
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
        // Only the intent is unavailable. Keep the receiver's label,
        // value, children and any independent native actions intact.
        accessibilityAddTraits([])
    }
}

// The app's Vision requests produce text observations. Preserve the complete
// value, enum, conformance and async signatures. iOS 16 has no Swift Vision
// requests: RecognizeTextRequest runs the system VNRecognizeTextRequest (iOS 13+)
// on a background queue and converts its observations. The app reaches these
// types only through metadata accessors and exported members, so the stored
// layout is local. Approach after the audit (.ci/handoff/encore_gap.md item 15)
// of Encore-Lite shims/missing/frameworks/Vision.swift; written independently.
public protocol CCVisionImageProcessingRequest {
    associatedtype Result
    static var emptyResult: Result { get }
}

extension CCVisionImageProcessingRequest {
    public func perform(on image: CGImage, orientation: CGImagePropertyOrientation?) async throws -> Result {
        if let request = self as? CCVisionRecognizeTextRequest,
           let observations = try await request.ccRecognize(image, orientation) as? Result {
            return observations
        }
        return Self.emptyResult
    }
}

// Cancellation reaches the request from another thread.
private final class CCVisionWork: @unchecked Sendable {
    private let lock = NSLock()
    private var request: VNRequest?
    private var stopped = false
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    func start(_ r: VNRequest) -> Bool {
        lock.lock(); defer { lock.unlock() }
        request = r
        return !stopped
    }
    func cancel() {
        lock.lock(); stopped = true; let r = request; lock.unlock()
        r?.cancel()
    }
}

public struct CCVisionRecognizeTextRequest: CCVisionImageProcessingRequest {
    public enum Revision { case first }
    public init(_ revision: Revision?) {}
    // An explicit zero is a real setting. Leave the Vision property
    // untouched unless the caller invoked the setter.
    private var minimumHeight: Float?
    public var minimumTextHeightFraction: Float {
        get { minimumHeight ?? VNRecognizeTextRequest().minimumTextHeight }
        set { minimumHeight = newValue }
    }
    public var usesLanguageCorrection: Bool = true
    public var automaticallyDetectsLanguage: Bool = false
    public static var emptyResult: [CCVisionRecognizedTextObservation] { [] }

    func makeNativeRequest() -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        if let minimumHeight { request.minimumTextHeight = minimumHeight }
        request.usesLanguageCorrection = usesLanguageCorrection
        request.automaticallyDetectsLanguage = automaticallyDetectsLanguage
        return request
    }

    func ccRecognize(_ image: CGImage, _ orientation: CGImagePropertyOrientation?) async throws
        -> [CCVisionRecognizedTextObservation] {
        try Task.checkCancellation()
        let work = CCVisionWork()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let request = self.makeNativeRequest()
                    guard work.start(request) else { continuation.resume(throwing: CancellationError()); return }
                    let handler = orientation.map { VNImageRequestHandler(cgImage: image, orientation: $0, options: [:]) }
                        ?? VNImageRequestHandler(cgImage: image, options: [:])
                    do {
                        try handler.perform([request])
                        if work.cancelled { continuation.resume(throwing: CancellationError()); return }
                        continuation.resume(returning: (request.results ?? []).map(CCVisionRecognizedTextObservation.init))
                    } catch {
                        // The app cannot match Vision's error type here. An image the system cannot
                        // read (e.g. 1x1) gives no observation, as the earlier empty result did.
                        if work.cancelled { continuation.resume(throwing: CancellationError()) }
                        else { continuation.resume(returning: []) }
                    }
                }
            }
        }, onCancel: { work.cancel() }, isolation: nil)
    }
}

public enum CCVisionCoordinateOrigin { case lowerLeft, upperLeft }

// Normalized coordinates with a lower-left origin, as Vision reports them.
public struct CCVisionNormalizedPoint {
    fileprivate let point: CGPoint
    init(_ point: CGPoint = .zero) { self.point = point }
    public func toImageCoordinates(_ size: CGSize, origin: CCVisionCoordinateOrigin) -> CGPoint {
        CGPoint(x: point.x * size.width,
                y: (origin == .upperLeft ? 1 - point.y : point.y) * size.height)
    }
}

public struct CCVisionNormalizedRect {
    fileprivate let rect: CGRect
    init(_ rect: CGRect = .zero) { self.rect = rect }
    public func toImageCoordinates(_ size: CGSize, origin: CCVisionCoordinateOrigin) -> CGRect {
        CGRect(x: rect.minX * size.width,
               y: (origin == .upperLeft ? 1 - rect.maxY : rect.minY) * size.height,
               width: rect.width * size.width, height: rect.height * size.height)
    }
}

public protocol CCVisionQuadrilateralProviding {}
extension CCVisionQuadrilateralProviding {
    // The shared Vision aliases use the same resilient coordinate types
    // for all three app profiles. Preserve earlier public Swift entry points.
    public var g16_boundingBox: CCNormalizedRect {
        CCNormalizedRect(normalizedRect: boundingBox.rect)
    }
    public var boundingBox: CCVisionNormalizedRect {
        (self as? CCVisionRecognizedTextObservation)?.box ?? CCVisionNormalizedRect()
    }
}

public struct CCVisionRecognizedTextObservation: CCVisionQuadrilateralProviding {
    public var g16_topLeft: CCNormalizedPoint { CCNormalizedPoint(normalizedPoint: topLeft.point) }
    public var g16_bottomLeft: CCNormalizedPoint { CCNormalizedPoint(normalizedPoint: bottomLeft.point) }
    public var g16_bottomRight: CCNormalizedPoint { CCNormalizedPoint(normalizedPoint: bottomRight.point) }
    public let topLeft: CCVisionNormalizedPoint
    public let bottomLeft: CCVisionNormalizedPoint
    public let bottomRight: CCVisionNormalizedPoint
    let topRight: CCVisionNormalizedPoint
    let box: CCVisionNormalizedRect
    private let candidates: [CCVisionRecognizedText]
    public init() {
        topLeft = CCVisionNormalizedPoint(); bottomLeft = topLeft; bottomRight = topLeft; topRight = topLeft
        box = CCVisionNormalizedRect(); candidates = []
    }
    init(_ observation: VNRecognizedTextObservation) {
        topLeft = CCVisionNormalizedPoint(observation.topLeft)
        bottomLeft = CCVisionNormalizedPoint(observation.bottomLeft)
        bottomRight = CCVisionNormalizedPoint(observation.bottomRight)
        topRight = CCVisionNormalizedPoint(observation.topRight)
        box = CCVisionNormalizedRect(observation.boundingBox)
        // Vision returns at most 10 candidates, best first.
        candidates = observation.topCandidates(10).map { CCVisionRecognizedText(string: $0.string, confidence: $0.confidence) }
    }
    public func topCandidates(_ maxCandidateCount: Int) -> [CCVisionRecognizedText] {
        Array(candidates.prefix(max(0, maxCandidateCount)))
    }
}

public struct CCVisionRecognizedText {
    public let string: String
    let confidence: Float
    init(string: String = "", confidence: Float = 0) { self.string = string; self.confidence = confidence }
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
