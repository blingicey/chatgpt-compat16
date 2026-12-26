#if targetEnvironment(simulator)
// Borrow the typed query result only for a comparison. No row values
// are bridged into app state or printed.
@_cdecl("cc_query_fixture_value")
public func ccQueryFixtureValue(_ type: UnsafeRawPointer?, _ value: UnsafeRawPointer,
                                _ kind: Int32) -> Int32 {
    func same<T>(_ t: T.Type) -> Bool { type == unsafeBitCast(t, to: UnsafeRawPointer.self) }
    let ok: Bool
    switch kind {
    case 1: ok = same(Int.self) && value.load(as: Int.self) == 17
    case 2: ok = (type == nil || same(String.self)) && value.assumingMemoryBound(to: String.self).pointee == "local"
    case 3: ok = same(Bool.self) && value.load(as: Bool.self)
    case 4: ok = same(Int?.self) && value.assumingMemoryBound(to: Int?.self).pointee == 17
    case 5: ok = same(String?.self) && value.assumingMemoryBound(to: String?.self).pointee == "local"
    default: ok = false
    }
    return ok ? 1 : 0
}
#endif
