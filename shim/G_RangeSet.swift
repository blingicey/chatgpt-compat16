// lib_Swift.swiftinterface 17349-17480. Neither type is frozen. Calls
// inlined into the client mutate _ranges via its yielding modify accessor.
public struct CCRangeSet<Bound: Comparable> {
    public struct Ranges: RandomAccessCollection {
        fileprivate var storage: [Range<Bound>] = []
        public var startIndex: Int { storage.startIndex }
        public var endIndex: Int { storage.endIndex }
        public subscript(index: Int) -> Range<Bound> { storage[index] }

        // Storage is sorted and disjoint. Touching ranges coalesce as well.
        @discardableResult
        public mutating func _insert(contentsOf range: Range<Bound>) -> Bool {
            guard !range.isEmpty else { return false }
            var lo = 0, hi = storage.count
            while lo < hi {
                let mid = lo + (hi - lo) / 2
                if storage[mid].upperBound < range.lowerBound { lo = mid + 1 }
                else { hi = mid }
            }
            if lo < storage.count, storage[lo].lowerBound <= range.lowerBound,
               range.upperBound <= storage[lo].upperBound { return false }
            var first = range.lowerBound, last = range.upperBound
            while hi < storage.count && storage[hi].lowerBound <= last {
                first = Swift.min(first, storage[hi].lowerBound)
                last = Swift.max(last, storage[hi].upperBound)
                hi += 1
            }
            storage.replaceSubrange(lo..<hi, with: [first..<last])
            return true
        }
    }

    public var _ranges = Ranges()
    public var ranges: Ranges { _ranges }
    public init() {}
    public init(_ range: Range<Bound>) { _ranges._insert(contentsOf: range) }

    public init<S: Sequence>(_ ranges: S) where S.Element == Range<Bound> {
        // Sort once so input in descending order does not repeatedly shift the array.
        for r in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            _ranges._insert(contentsOf: r)
        }
    }

    @discardableResult
    public mutating func insert<C: Collection>(_ index: Bound, within collection: C) -> Bool
        where C.Index == Bound {
        _ranges._insert(contentsOf: index..<collection.index(after: index))
    }

    public func isSubset(of other: Self) -> Bool {
        var i = 0
        for r in _ranges.storage {
            while i < other._ranges.endIndex && other._ranges[i].upperBound <= r.lowerBound { i += 1 }
            guard i < other._ranges.endIndex, other._ranges[i].lowerBound <= r.lowerBound,
                  r.upperBound <= other._ranges[i].upperBound else { return false }
        }
        return true
    }

    public __consuming func intersection(_ other: Self) -> Self {
        var result = Self()
        var i = 0, j = 0
        while i < _ranges.endIndex && j < other._ranges.endIndex {
            let a = _ranges[i], b = other._ranges[j]
            let lo = Swift.max(a.lowerBound, b.lowerBound)
            let hi = Swift.min(a.upperBound, b.upperBound)
            if lo < hi { result._ranges.storage.append(lo..<hi) }
            if a.upperBound <= b.upperBound { i += 1 }
            if b.upperBound <= a.upperBound { j += 1 }
        }
        return result
    }
}

// The client forms IndexingIterator and lazy map/flatten chains over this type.
// Keep the original collection and index values, including nonzero slice bounds.
// Storage is shared with subsequences, so existing indices remain valid.
public struct CCDiscontiguousSlice<Base: Collection>: Collection {
    public typealias SubSequence = CCDiscontiguousSlice<Base>
    public struct Index: Comparable {
        public let base: Base.Index
        fileprivate let piece: Int
        public static func == (lhs: Self, rhs: Self) -> Bool { lhs.base == rhs.base }
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.base < rhs.base }
    }

    private let base: Base
    private let pieces: [Range<Base.Index>]
    public private(set) var startIndex: Index
    public private(set) var endIndex: Index

    fileprivate init(_ base: Base, removing excluded: CCRangeSet<Base.Index>) {
        self.base = base
        var kept = [Range<Base.Index>]()
        var cursor = base.startIndex
        for r in excluded.ranges {
            if cursor >= base.endIndex { break }
            if cursor < r.lowerBound { kept.append(cursor..<Swift.min(r.lowerBound, base.endIndex)) }
            cursor = Swift.max(cursor, r.upperBound)
        }
        if cursor < base.endIndex { kept.append(cursor..<base.endIndex) }
        pieces = kept
        startIndex = Index(base: kept.first?.lowerBound ?? base.endIndex, piece: 0)
        endIndex = Index(base: base.endIndex, piece: kept.count)
    }

    public func index(after i: Index) -> Index {
        let next = base.index(after: i.base)
        if next < pieces[i.piece].upperBound { return Index(base: next, piece: i.piece) }
        let piece = i.piece + 1
        if piece == pieces.count { return endIndex }
        return Index(base: pieces[piece].lowerBound, piece: piece)
    }

    public subscript(i: Index) -> Base.Element { base[i.base] }

    public subscript(bounds: Range<Index>) -> Self {
        var slice = self
        slice.startIndex = bounds.lowerBound
        slice.endIndex = bounds.upperBound
        return slice
    }
}

extension Collection {
    public func removingSubranges(_ subranges: CCRangeSet<Index>) -> CCDiscontiguousSlice<Self> {
        CCDiscontiguousSlice(self, removing: subranges)
    }
}
