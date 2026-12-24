// Swift 6 (iOS 18) AsyncIteratorProtocol additions: `associatedtype Failure` and `next(isolation:)`.
// iOS 16 witness tables have neither, so:
//  - the dispatch thunk for next(isolation:) calls the old `next()` requirement (isolation ignored);
//  - Failure is reported as `any Error` by our swift_getAssociatedTypeWitness wrapper (shim/mangled.c),
//    keyed on the NULL Failure descriptors and the original requirement base.
@available(iOS 18, *)
extension AsyncIteratorProtocol {
    // Implementation behind the dispatch thunk (thin convention: Self/wtable in x3/x4, error buffer x5);
    // shim/runtime2.s exports the real thunk (witness_method convention: error buffer x3, Self/wtable x4/x5).
    @_silgen_name("cc_next_isolation_impl")
    public mutating func __cc_nextIsolationDispatch(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        do { return try await next() }
        catch {
            guard let failure = error as? Failure else { return nil }
            throw failure
        }
    }

    /// default implementation (extension in Swift)
    public mutating func next(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        do { return try await next() }
        catch {
            guard let failure = error as? Failure else { return nil }
            throw failure
        }
    }
}

@_cdecl("cc_any_error_metadata")
public func ccAnyErrorMetadata() -> UnsafeRawPointer {
    unsafeBitCast((any Error).self as Any.Type, to: UnsafeRawPointer.self)
}
