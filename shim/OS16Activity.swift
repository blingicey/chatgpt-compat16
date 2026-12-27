import ActivityKit
import Foundation

// Keep the content, sequence and iterator resilient in a single module.
// Never hand a stand-in value to ActivityKit or load new metadata on 16.0.
public struct CCActivityContent<State: Codable & Hashable> {
    public let state: State
    public let staleDate: Date?
    public let relevanceScore: Double

    public init(state: State, staleDate: Date?, relevanceScore: Double) {
        self.state = state
        self.staleDate = staleDate
        self.relevanceScore = relevanceScore
    }

    init(_ fields: (State, Date?, Double)) {
        self.init(state: fields.0, staleDate: fields.1, relevanceScore: fields.2)
    }
}

@available(iOS 16.1, *)
@_silgen_name("cc16_activity_request")
private func cc16ActivityRequest<A: ActivityAttributes>(
    _ attributes: A, _ state: A.ContentState, _ date: Date?, _ score: Double, _ push: PushType?
) throws -> Activity<A>
@available(iOS 16.1, *)
@_silgen_name("cc16_activity_read")
private func cc16ActivityRead<A: ActivityAttributes>(_ live: Activity<A>) -> (A.ContentState, Date?, Double)
@available(iOS 16.1, *)
@_silgen_name("cc16_activity_update")
private func cc16ActivityUpdate<A: ActivityAttributes>(
    _ live: Activity<A>, _ state: A.ContentState, _ date: Date?, _ score: Double,
    _ alert: AlertConfiguration?
) async
@available(iOS 16.1, *)
@_silgen_name("cc16_activity_end")
private func cc16ActivityEnd<A: ActivityAttributes>(
    _ live: Activity<A>, _ state: A.ContentState?, _ date: Date?, _ score: Double,
    _ policy: ActivityUIDismissalPolicy
) async
@available(iOS 16.1, *)
@_silgen_name("cc16_activity_events")
private func cc16ActivityEvents<A: ActivityAttributes>(
    _ live: Activity<A>
) -> () async -> (A.ContentState, Date?, Double)?

// The imported functions are the class dispatch entries, including three
// async records. Swift extension methods take the same receiver. The SDK
// labels the public framework as 16.1 but all state-only entries exist at
// the private install name on 16.0 as well.
@available(iOS 16.1, *)
extension Activity {
    @_silgen_name("$s11ActivityKit0A0C7request10attributes7content8pushTypeACyxGx_AA0A7ContentVy0H5StateQzGAA04PushG0VSgtKFZ")
    public static func cc16Start(attributes: Attributes, content: CCActivityContent<Attributes.ContentState>,
                                 pushType: PushType?) throws -> Activity<Attributes> {
        try cc16ActivityRequest(attributes, content.state, content.staleDate, content.relevanceScore, pushType)
    }

    @_silgen_name("$s11ActivityKit0A0C7contentAA0A7ContentVy0D5StateQzGvgTj")
    public func cc16Snapshot() -> CCActivityContent<Attributes.ContentState> {
        CCActivityContent(cc16ActivityRead(self))
    }

    // Claude also refers to the exported property descriptor in a generic
    // key path. Generate it from a real resilient property of this type.
    public var g16_content: CCActivityContent<Attributes.ContentState> { cc16Snapshot() }

    @_silgen_name("$s11ActivityKit0A0C6updateyyAA0A7ContentVy0D5StateQzGYaFTj")
    public func cc16Replace(_ value: CCActivityContent<Attributes.ContentState>) async {
        await cc16ActivityUpdate(self, value.state, value.staleDate, value.relevanceScore, nil)
    }

    @_silgen_name("$s11ActivityKit0A0C6update_18alertConfigurationyAA0A7ContentVy0F5StateQzG_AA05AlertE0VSgtYaFTj")
    public func cc16Replace(_ value: CCActivityContent<Attributes.ContentState>, alert: AlertConfiguration?) async {
        await cc16ActivityUpdate(self, value.state, value.staleDate, value.relevanceScore, alert)
    }

    @_silgen_name("$s11ActivityKit0A0C3end_15dismissalPolicyyAA0A7ContentVy0F5StateQzGSg_AA0a11UIDismissalE0VtYaFTj")
    public func cc16Finish(_ value: CCActivityContent<Attributes.ContentState>?,
                           policy: ActivityUIDismissalPolicy) async {
        await cc16ActivityEnd(self, value?.state, value?.staleDate, value?.relevanceScore ?? 0, policy)
    }

    public struct g16_ContentUpdates: AsyncSequence {
        public typealias Element = CCActivityContent<Attributes.ContentState>
        let subscribe: () -> () async -> (Attributes.ContentState, Date?, Double)?

        public func makeAsyncIterator() -> Iterator { Iterator(read: subscribe()) }

        public struct Iterator: AsyncIteratorProtocol {
            let read: () async -> (Attributes.ContentState, Date?, Double)?
            public mutating func next() async -> Element? {
                guard let event = await read() else { return nil }
                return Element(event)
            }
        }
    }

    @_silgen_name("$s11ActivityKit0A0C14contentUpdatesAC07ContentD0Vyx_GvgTj")
    public func cc16Snapshots() -> g16_ContentUpdates {
        g16_ContentUpdates { cc16ActivityEvents(self) }
    }
}
