// Keep calls to ActivityKit 16.2 in an image that does not publish the
// compatibility aliases. Calling these symbols from the exporting image
// would let the linker route the bridge back to itself.
import ActivityKit
import Foundation

// Do not allocate native ActivityContent or ContentUpdates storage until
// after checking availability. Generic value layout needs type metadata.
@available(iOS 16.2, *)
private enum NativeActivity {
    static func fields<S: Codable & Hashable>(_ data: ActivityContent<S>) -> (S, Date?, Double) {
        (data.state, data.staleDate, data.relevanceScore)
    }

    @inline(never)
    static func request<A: ActivityAttributes>(
        _ attributes: A, _ state: A.ContentState, _ date: Date?, _ score: Double, _ push: PushType?
    ) throws -> Activity<A> {
        try Activity<A>.request(attributes: attributes,
            content: ActivityContent(state: state, staleDate: date, relevanceScore: score), pushType: push)
    }

    @inline(never)
    static func read<A: ActivityAttributes>(_ live: Activity<A>) -> (A.ContentState, Date?, Double) {
        fields(live.content)
    }

    @inline(never)
    static func update<A: ActivityAttributes>(
        _ live: Activity<A>, _ state: A.ContentState, _ date: Date?, _ score: Double, _ alert: AlertConfiguration?
    ) async {
        let content = ActivityContent(state: state, staleDate: date, relevanceScore: score)
        if let alert { await live.update(content, alertConfiguration: alert) }
        else { await live.update(content) }
    }

    @inline(never)
    static func end<A: ActivityAttributes>(
        _ live: Activity<A>, _ state: A.ContentState?, _ date: Date?, _ score: Double,
        _ policy: ActivityUIDismissalPolicy
    ) async {
        let final = state.map { ActivityContent(state: $0, staleDate: date, relevanceScore: score) }
        await live.end(final, dismissalPolicy: policy)
    }

    @inline(never)
    static func events<A: ActivityAttributes>(
        _ live: Activity<A>
    ) -> () async -> (A.ContentState, Date?, Double)? {
        var cursor = live.contentUpdates.makeAsyncIterator()
        return {
            guard let value = await cursor.next() else { return nil }
            return fields(value)
        }
    }

    #if targetEnvironment(simulator)
    @inline(never)
    static func probe<S: Codable & Hashable>(_ state: S, _ date: Date?, _ score: Double) -> (S, Date?, Double) {
        fields(ActivityContent(state: state, staleDate: date, relevanceScore: score))
    }
    #endif
}

// The app also runs against the 16.0 private framework. All the state-only
// calls below are present there under the same names as in 16.1.
@available(iOS 16.1, *)
@_silgen_name("cc16_activity_request")
public func cc16ActivityRequest<A: ActivityAttributes>(
    _ attributes: A, _ state: A.ContentState, _ date: Date?, _ score: Double,
    _ push: PushType?
) throws -> Activity<A> {
    if #available(iOS 16.2, *) {
        return try NativeActivity.request(attributes, state, date, score, push)
    }
    return try Activity<A>.request(attributes: attributes, contentState: state, pushType: push)
}

@available(iOS 16.1, *)
@_silgen_name("cc16_activity_read")
public func cc16ActivityRead<A: ActivityAttributes>(_ live: Activity<A>) -> (A.ContentState, Date?, Double) {
    if #available(iOS 16.2, *) { return NativeActivity.read(live) }
    return (live.contentState, nil, 0)
}

@available(iOS 16.1, *)
@_silgen_name("cc16_activity_update")
public func cc16ActivityUpdate<A: ActivityAttributes>(
    _ live: Activity<A>, _ state: A.ContentState, _ date: Date?, _ score: Double,
    _ alert: AlertConfiguration?
) async {
    if #available(iOS 16.2, *) {
        await NativeActivity.update(live, state, date, score, alert)
    } else if let alert {
        await live.update(using: state, alertConfiguration: alert)
    } else {
        await live.update(using: state)
    }
}

@available(iOS 16.1, *)
@_silgen_name("cc16_activity_end")
public func cc16ActivityEnd<A: ActivityAttributes>(
    _ live: Activity<A>, _ state: A.ContentState?, _ date: Date?, _ score: Double,
    _ policy: ActivityUIDismissalPolicy
) async {
    if #available(iOS 16.2, *) {
        await NativeActivity.end(live, state, date, score, policy)
    } else {
        await live.end(using: state, dismissalPolicy: policy)
    }
}

// A fresh iterator per subscription. Await each event on demand, so that
// cancellation and completion are exactly those of the system sequence.
@available(iOS 16.1, *)
@_silgen_name("cc16_activity_events")
public func cc16ActivityEvents<A: ActivityAttributes>(
    _ live: Activity<A>
) -> () async -> (A.ContentState, Date?, Double)? {
    if #available(iOS 16.2, *) { return NativeActivity.events(live) }
    var cursor = live.contentStateUpdates.makeAsyncIterator()
    return {
        guard let state = await cursor.next() else { return nil }
        return (state, nil, 0)
    }
}

#if targetEnvironment(simulator)
@available(iOS 16.1, *)
@_silgen_name("cc16_activity_probe")
public func cc16ActivityProbe<A: ActivityAttributes>(
    _ attributes: A, _ state: A.ContentState, _ date: Date?, _ score: Double
) -> (A.ContentState, Date?, Double) {
    if #available(iOS 16.2, *) { return NativeActivity.probe(state, date, score) }
    return (state, nil, 0)
}
#endif
