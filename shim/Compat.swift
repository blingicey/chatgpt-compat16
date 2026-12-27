// GPTCompat16 — real back-fills for iOS 17/18 Swift APIs used by ChatGPT 1.2026.x.
// Everything not implemented here gets a trap stub (tools/gen_stubs.py) that logs its name.

import Foundation
// MARK: - Swift runtime: Array<AnyObject> pre-specializations (libswiftCore iOS 17+)
// Same declaration kind (method on the same struct layout) => same calling convention.

extension Array where Element == AnyObject {
    @_silgen_name("$sSa034_makeUniqueAndReserveCapacityIfNotB0yyFyXl_Ts5")
    public mutating func __cc_makeUniqueAndReserveCapacityIfNotUnique() {
        reserveCapacity(count)            // copies when the buffer is shared
    }

    @_silgen_name("$sSa16_createNewBuffer14bufferIsUnique15minimumCapacity13growForAppendySb_SiSbtFyXl_Ts5")
    public mutating func __cc_createNewBuffer(bufferIsUnique: Bool, minimumCapacity: Int, growForAppend: Bool) {
        reserveCapacity(Swift.max(minimumCapacity, count, growForAppend ? capacity &* 2 : 0))
    }

    @_silgen_name("$sSa37_appendElementAssumeUniqueAndCapacity_03newB0ySi_xntFyXl_Ts5")
    public mutating func __cc_appendElementAssumeUniqueAndCapacity(_ oldCount: Int, newElement: __owned AnyObject) {
        append(newElement)
    }

    // _ArrayBuffer<AnyObject> has the same single-word layout as Array<AnyObject>.
    @_silgen_name("$ss12_ArrayBufferV19_getElementSlowPathyyXlSiFyXl_Ts5")
    public func __cc_getElementSlowPath(_ i: Int) -> AnyObject {
        self[i]
    }

    @_silgen_name("$ss12_ArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5")
    public __consuming func __cc_consumeAndCreateNew(bufferIsUnique: Bool, minimumCapacity: Int, growForAppend: Bool) -> [AnyObject] {
        var copy = [AnyObject]()
        copy.reserveCapacity(Swift.max(minimumCapacity, count, growForAppend ? capacity &* 2 : 0))
        copy.append(contentsOf: self)
        return copy
    }
}

extension ContiguousArray where Element == AnyObject {
    @_silgen_name("$ss15ContiguousArrayV034_makeUniqueAndReserveCapacityIfNotD0yyFyXl_Ts5")
    public mutating func __cc_makeUniqueAndReserveCapacityIfNotUnique() {
        reserveCapacity(count)
    }

    @_silgen_name("$ss15ContiguousArrayV12_endMutationyyFyXl_Ts5")
    public mutating func __cc_endMutation() {}

    @_silgen_name("$ss15ContiguousArrayV15reserveCapacityyySiFyXl_Ts5")
    public mutating func __cc_reserveCapacity(_ n: Int) {
        reserveCapacity(n)
    }

    @_silgen_name("$ss15ContiguousArrayV20_reserveCapacityImpl07minimumD013growForAppendySi_SbtFyXl_Ts5")
    public mutating func __cc_reserveCapacityImpl(minimumCapacity: Int, growForAppend: Bool) {
        // reserveCapacity must also make shared storage unique when no growth is needed.
        let grow = growForAppend && minimumCapacity > capacity && capacity <= Int.max / 2
        reserveCapacity(grow ? Swift.max(minimumCapacity, capacity * 2) : minimumCapacity)
    }

    @_silgen_name("$ss15ContiguousArrayV36_reserveCapacityAssumingUniqueBuffer8oldCountySi_tFyXl_Ts5")
    public mutating func __cc_reserveCapacityAssumingUniqueBuffer(oldCount: Int) {
        if capacity < oldCount &+ 1 { reserveCapacity(Swift.max(oldCount &+ 1, capacity &* 2)) }
    }

    @_silgen_name("$ss15ContiguousArrayV37_appendElementAssumeUniqueAndCapacity_03newD0ySi_xntFyXl_Ts5")
    public mutating func __cc_appendElementAssumeUniqueAndCapacity(_ oldCount: Int, newElement: __owned AnyObject) {
        append(newElement)
    }

    @_silgen_name("$ss22_ContiguousArrayBufferV20_consumeAndCreateNew14bufferIsUnique15minimumCapacity13growForAppendAByxGSb_SiSbtFyXl_Ts5")
    public __consuming func __cc_consumeAndCreateNew(bufferIsUnique: Bool, minimumCapacity: Int, growForAppend: Bool) -> ContiguousArray<AnyObject> {
        var copy = ContiguousArray<AnyObject>()
        copy.reserveCapacity(Swift.max(minimumCapacity, count, growForAppend ? capacity &* 2 : 0))
        copy.append(contentsOf: self)
        return copy
    }
}

extension Array where Element == AnyObject {
    // _ArrayBuffer<AnyObject>._copyContents(initializing:) -> (IndexingIterator<_ArrayBuffer>, Int)
    // IndexingIterator<_ArrayBuffer<T>> and IndexingIterator<[T]> have the same layout.
    @_silgen_name("$ss12_ArrayBufferV13_copyContents12initializings16IndexingIteratorVyAByxGG_SitSryxG_tFyXl_Ts5")
    public __consuming func __cc_copyContents(initializing buffer: UnsafeMutableBufferPointer<AnyObject>)
        -> (IndexingIterator<[AnyObject]>, Int) {
        var it = makeIterator()
        var i = 0
        while i < buffer.count, let e = it.next() {
            (buffer.baseAddress! + i).initialize(to: e)
            i += 1
        }
        return (it, i)
    }
}

// MARK: - _Concurrency

extension AsyncStream {
    @_silgen_name("$sScS10makeStream2of15bufferingPolicyScSyxG6stream_ScS12ContinuationVyx_G12continuationtxm_AG09BufferingE0Oyx__GtFZ")
    public static func __cc_makeStream(of elementType: Element.Type, bufferingPolicy limit: Continuation.BufferingPolicy)
        -> (stream: AsyncStream<Element>, continuation: AsyncStream<Element>.Continuation) {
        var c: Continuation!
        let s = AsyncStream(elementType, bufferingPolicy: limit) { c = $0 }
        return (s, c)
    }
}