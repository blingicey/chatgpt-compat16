// Do not substitute a two-word struct for Builtin.Int128. In particular,
// Optional<Int128> and the generic contentsOf overloads have distinct ABIs.
// Availability only permits spelling those types. The bodies use 64-bit
// container requirements and the SDK's transparent two-word bit pattern.
@available(iOS 18, *)
private func gSigned(_ v: Int64) -> Int128 {
    Int128(_low: UInt64(bitPattern: v), _high: v < 0 ? -1 : 0)
}
@available(iOS 18, *)
private func gUnsigned(_ v: UInt64) -> UInt128 {
    UInt128(_low: v, _high: 0)
}

@available(iOS 18, *)
private func gNarrow(_ value: Int128, path: [CodingKey]) throws -> Int64 {
    let (low, high) = unsafeBitCast(value, to: (Int64, Int64).self)
    guard high == (low < 0 ? -1 : 0) else {
        throw EncodingError.invalidValue((low, high), .init(codingPath: path, debugDescription: "Int128 exceeds Int64"))
    }
    return low
}
@available(iOS 18, *)
private func gNarrow(_ value: UInt128, path: [CodingKey]) throws -> UInt64 {
    let (low, high) = unsafeBitCast(value, to: (UInt64, UInt64).self)
    guard high == 0 else {
        throw EncodingError.invalidValue((low, high), .init(codingPath: path, debugDescription: "UInt128 exceeds UInt64"))
    }
    return low
}

@available(iOS 18, *)
extension KeyedEncodingContainerProtocol {
    public mutating func g16_encode(_ value: Int128, forKey key: Key) throws {
        try encode(gNarrow(value, path: codingPath), forKey: key)
    }
    public mutating func g16_encodeIfPresent(_ value: Int128?, forKey key: Key) throws {
        if let n = value { try g16_encode(n, forKey: key) }
    }
    public mutating func g16_encode(_ value: UInt128, forKey key: Key) throws {
        try encode(gNarrow(value, path: codingPath), forKey: key)
    }
    public mutating func g16_encodeIfPresent(_ value: UInt128?, forKey key: Key) throws {
        if let n = value { try g16_encode(n, forKey: key) }
    }
}

@available(iOS 18, *)
extension KeyedDecodingContainerProtocol {
    public func g16_decode(_ type: Int128.Type, forKey key: Key) throws -> Int128 {
        gSigned(try decode(Int64.self, forKey: key))
    }
    public func g16_decodeIfPresent(_ type: Int128.Type, forKey key: Key) throws -> Int128? {
        guard let n = try decodeIfPresent(Int64.self, forKey: key) else { return nil }
        return gSigned(n)
    }
    public func g16_decode(_ type: UInt128.Type, forKey key: Key) throws -> UInt128 {
        gUnsigned(try decode(UInt64.self, forKey: key))
    }
    public func g16_decodeIfPresent(_ type: UInt128.Type, forKey key: Key) throws -> UInt128? {
        guard let n = try decodeIfPresent(UInt64.self, forKey: key) else { return nil }
        return gUnsigned(n)
    }
}

@available(iOS 18, *)
extension UnkeyedEncodingContainer {
    public mutating func g16_encode(_ value: Int128) throws {
        try encode(gNarrow(value, path: codingPath))
    }
    public mutating func g16_encode<S: Sequence>(contentsOf values: S) throws where S.Element == Int128 {
        for value in values { try g16_encode(value) }
    }
    public mutating func g16_encode(_ value: UInt128) throws {
        try encode(gNarrow(value, path: codingPath))
    }
    public mutating func g16_encode<S: Sequence>(contentsOf values: S) throws where S.Element == UInt128 {
        for value in values { try g16_encode(value) }
    }
}

@available(iOS 18, *)
extension UnkeyedDecodingContainer {
    public mutating func g16_decode(_ type: Int128.Type) throws -> Int128 {
        gSigned(try decode(Int64.self))
    }
    public mutating func g16_decodeIfPresent(_ type: Int128.Type) throws -> Int128? {
        guard let n = try decodeIfPresent(Int64.self) else { return nil }
        return gSigned(n)
    }
    public mutating func g16_decode(_ type: UInt128.Type) throws -> UInt128 {
        gUnsigned(try decode(UInt64.self))
    }
    public mutating func g16_decodeIfPresent(_ type: UInt128.Type) throws -> UInt128? {
        guard let n = try decodeIfPresent(UInt64.self) else { return nil }
        return gUnsigned(n)
    }
}

@available(iOS 18, *)
extension SingleValueEncodingContainer {
    public mutating func g16_encode(_ value: Int128) throws {
        try encode(gNarrow(value, path: codingPath))
    }
    public mutating func g16_encode(_ value: UInt128) throws {
        try encode(gNarrow(value, path: codingPath))
    }
}

@available(iOS 18, *)
extension SingleValueDecodingContainer {
    public func g16_decode(_ type: Int128.Type) throws -> Int128 {
        gSigned(try decode(Int64.self))
    }
    public func g16_decode(_ type: UInt128.Type) throws -> UInt128 {
        gUnsigned(try decode(UInt64.self))
    }
}
