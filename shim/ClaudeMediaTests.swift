#if targetEnvironment(simulator)
import ActivityKit
import Foundation
import HealthKit
import SwiftUI

@_silgen_name("cc_media_probe_unit")
private func ccMediaProbeUnit() -> Int32

@available(iOS 16.1, *)
private struct CCPushUpdateFixture: ActivityAttributes {
    typealias ContentState = Int
}

// One registered attribute type, no running activity. Use an actual
// AsyncSequence witness and the static producer without starting an
// activity, consulting authorization, or requesting a system token.
private func ccMediaEnded<S: AsyncSequence>(_ stream: S) async -> Bool where S.Element == Data {
    do {
        for try await _ in stream { return false }
        return true
    } catch { return false }
}

private func ccProbeQuery<Q: CCHKAsyncQuery>(_ descriptor: Q, _ store: HKHealthStore) async throws -> Q.Output {
    try await descriptor.result(for: store)
}

private func ccProbeUnsupported(_ body: () async throws -> Void) async -> Bool {
    do {
        try await body()
        return false
    } catch {
        return (error as? CocoaError)?.code == .featureUnsupported
    }
}

@MainActor
func ccTestClaudeMedia(_ log: CCRoundLog) async {
    if #available(iOS 16.1, *) {
        let producers = [Activity<CCPushUpdateFixture>.ccRemoteStartUpdates]
        var ended = 0
        for produce in producers where !Task.isCancelled {
            if await ccMediaEnded(produce()) { ended += 1 }
        }
        log.check(ended == 1, "activity.empty", "one finished stream, no event", "ended=\(ended)")
    }

    let intent = CCOpenURLIntent()
    var labels = 0
    func label() -> Text { labels += 1; return Text("Test") }
    _ = Button(g16_intent: intent) { label() }
    _ = Toggle(isOn: false, g16_intent: intent) { label() }
    _ = Text("Test").g16_accessibilityAction(.default, intent: intent)
    log.check(labels == 2, "intent.labels", "2", "\(labels)")

    var request = CCVisionRecognizeTextRequest(nil)
    request.automaticallyDetectsLanguage = true
    request.minimumTextHeightFraction = 0.1
    request.usesLanguageCorrection = true
    let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    if let image = context?.makeImage(), let results = try? await request.perform(on: image, orientation: nil) {
        log.check(results.isEmpty && request.automaticallyDetectsLanguage && request.usesLanguageCorrection &&
                  request.minimumTextHeightFraction == 0.1, "ocr.empty", "0", "\(results.count)")
    } else {
        log.check(false, "ocr.empty", "0", "no result")
    }
    let item = CCVisionRecognizedTextObservation()
    let size = CGSize(width: 7, height: 9)
    let lower = item.bottomLeft.toImageCoordinates(size, origin: .lowerLeft)
    let upper = item.boundingBox.toImageCoordinates(size, origin: .upperLeft)
    log.check(lower == .zero && upper.minY == 9 && item.topCandidates(1).isEmpty,
              "ocr.coordinates", "0/9, empty", "\(lower.y)/\(upper.minY)")

    log.check(ccMediaProbeUnit() == 1, "health.unit", "dimensionless", "configuration only")
    let store = HKHealthStore()
    let unsupported = await ccProbeUnsupported {
        try await store.g16_requestAuthorization(toShare: [], read: [])
    }
    let sleep = ccMediaCategory(.sleepAnalysis)
    log.check(unsupported && sleep != nil, "health.unsupported", "no access, valid type",
              "unsupported=\(unsupported) category=\(sleep != nil)")
    let route = CCHKSamplePredicate<HKWorkoutRoute>.workoutRoute(nil)
    let descriptor = CCHKSampleQueryDescriptor(predicates: [route], sortDescriptors: [], limit: nil)
    var iterator = CCHKWorkoutRouteQueryDescriptor.Results().makeAsyncIterator()
    do {
        let samples = try await ccProbeQuery(descriptor, store)
        let first = try await iterator.next()
        log.check(samples.isEmpty && first == nil, "health.empty", "0, end", "count=\(samples.count)")
    } catch {
        log.check(false, "health.empty", "0, end", "error")
    }
    let predicate = CCHKSamplePredicate<HKQuantitySample>()
    let stats = CCHKStatisticsQueryDescriptor(predicate: predicate, options: .cumulativeSum)
    let collection = CCHKStatisticsCollectionQueryDescriptor(predicate: predicate, options: .cumulativeSum,
        anchorDate: Date(), intervalComponents: DateComponents(day: 1))
    let singleFailed = await ccProbeUnsupported { _ = try await ccProbeQuery(stats, store) }
    let collectionFailed = await ccProbeUnsupported { _ = try await ccProbeQuery(collection, store) }
    log.check(singleFailed && collectionFailed, "health.statistics", "unsupported",
              "single=\(singleFailed) collection=\(collectionFailed)")
}
#endif
