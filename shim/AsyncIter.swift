// Swift 6 (iOS 18) AsyncIteratorProtocol additions: `associatedtype Failure` and `next(isolation:)`.
// iOS 16 witness tables have neither, so:
//  - the dispatch thunk for next(isolation:) calls the old `next()` requirement (isolation ignored);
//  - Failure is reported as `any Error` by our swift_getAssociatedTypeWitness wrapper (shim/mangled.c),
//    keyed on our own copies of the Failure descriptors (shim/runtime2.s).
@available(iOS 18, *)
extension AsyncIteratorProtocol {
    @_silgen_name("$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTj")
    public mutating func __cc_nextIsolationDispatch(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        do { return try await next() } catch { throw error as! Failure }
    }

    /// default implementation (extension in Swift)
    public mutating func next(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        do { return try await next() } catch { throw error as! Failure }
    }
}

@_cdecl("cc_any_error_metadata")
public func ccAnyErrorMetadata() -> UnsafeRawPointer {
    unsafeBitCast((any Error).self as Any.Type, to: UnsafeRawPointer.self)
}
