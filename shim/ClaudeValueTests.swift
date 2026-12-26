#if targetEnvironment(simulator)
// The only stored field of ExactlyOne is a tuple of optionals. Construct
// each value with Swift's own Optional metadata and value witnesses.
@_cdecl("cc_pack_none")
func ccPackNone(_ raw: UnsafeRawPointer, _ dest: UnsafeMutableRawPointer) {
    func put<T>(_ type: T.Type) {
        dest.assumingMemoryBound(to: T?.self).initialize(to: nil)
    }
    let type = unsafeBitCast(raw, to: Any.Type.self)
    _openExistential(type, do: put)
}

@_cdecl("cc_pack_equal")
func ccPackEqual(_ raw: UnsafeRawPointer, _ a: UnsafeRawPointer, _ b: UnsafeRawPointer) -> Int32 {
    func test<T>(_ type: T.Type) -> Int32 {
        guard let left = a.load(as: T.self) as? any Hashable,
              let right = b.load(as: T.self) as? any Hashable else { return 0 }
        func box<U: Hashable>(_ v: U) -> AnyHashable { AnyHashable(v) }
        let x = box(left), y = box(right)
        return x == y && x.hashValue == y.hashValue &&
            x._rawHashValue(seed: 17) == y._rawHashValue(seed: 17) ? 1 : 0
    }
    let type = unsafeBitCast(raw, to: Any.Type.self)
    return _openExistential(type, do: test)
}
#endif
