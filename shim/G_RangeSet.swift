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
