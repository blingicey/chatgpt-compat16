// iOS 17 Dispatch: DispatchSerialQueue (= OS_dispatch_queue_serial) initializer, its Attributes
// option set, and its SerialExecutor role (custom actor executors backed by a serial queue).
import Dispatch
import Foundation
import ObjectiveC

/// DispatchSerialQueue.Attributes (resilient in Dispatch; aliased by tools/aliases.py SUBS)
public struct CCSerialQueueAttributes: OptionSet, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }
    public static let initiallyInactive = CCSerialQueueAttributes(rawValue: 1 << 2)
}

extension DispatchQueue {
    /// DispatchSerialQueue.init(label:qos:attributes:autoreleaseFrequency:target:)  (allocating init:
    /// metatype arrives in x20 exactly like `self` of a static method)
    @_silgen_name("$sSo24OS_dispatch_queue_serialC8DispatchE5label3qos10attributes20autoreleaseFrequency6targetABSS_AC0E3QoSVAbCE10AttributesVSo0a1_b1_C0CACE011AutoreleaseJ0OANSgtcfC")
    public static func __cc_serialQueueInit(label: String, qos: DispatchQoS, attributes: CCSerialQueueAttributes,
                                            autoreleaseFrequency: DispatchQueue.AutoreleaseFrequency,
                                            target: DispatchQueue?) -> DispatchQueue {
        let attrs: DispatchQueue.Attributes = attributes.contains(.initiallyInactive) ? [.initiallyInactive] : []
        return DispatchQueue(label: label, qos: qos, attributes: attrs, autoreleaseFrequency: autoreleaseFrequency, target: target)
    }

    /// DispatchSerialQueue.asUnownedSerialExecutor()  (iOS 17: the queue itself is a SerialExecutor)
    @_silgen_name("$sSo33OS_dispatch_queue_serial_executorC8DispatchE23asUnownedSerialExecutorSceyF")
    public func __cc_asUnownedSerialExecutor() -> UnownedSerialExecutor {
        CCQueueExecutor.for(self).asUnownedSerialExecutor()
    }
}

@_silgen_name("cc_mark_queue_executor")
private func ccMarkQueueExecutor(_ queue: UnsafeMutableRawPointer, _ owner: UnsafeMutableRawPointer,
                                 _ bits: UnsafeRawPointer?, _ length: Int)

/// A SerialExecutor running jobs on one DispatchQueue (one instance per queue, kept alive by the queue).
public final class CCQueueExecutor: SerialExecutor, @unchecked Sendable {
    let queue: DispatchQueue
    init(_ q: DispatchQueue) {
        queue = q
        withUnsafeBytes(of: UnownedSerialExecutor(ordinary: self)) { bytes in
            ccMarkQueueExecutor(Unmanaged.passUnretained(q).toOpaque(), Unmanaged.passUnretained(self).toOpaque(),
                                bytes.baseAddress, bytes.count)
        }
    }
    deinit {
        ccMarkQueueExecutor(Unmanaged.passUnretained(queue).toOpaque(), Unmanaged.passUnretained(self).toOpaque(), nil, 0)
    }

    private static var key: UInt8 = 0
    private static let lock = NSLock()
    static func `for`(_ q: DispatchQueue) -> CCQueueExecutor {
        lock.lock(); defer { lock.unlock() }
        if let e = objc_getAssociatedObject(q, &key) as? CCQueueExecutor { return e }
        let e = CCQueueExecutor(q)
        objc_setAssociatedObject(q, &key, e, .OBJC_ASSOCIATION_RETAIN)
        return e
    }

    public func enqueue(_ job: UnownedJob) {
        let ex = asUnownedSerialExecutor()
        queue.async { job.runSynchronously(on: ex) }
    }

    public func asUnownedSerialExecutor() -> UnownedSerialExecutor {
        UnownedSerialExecutor(ordinary: self)
    }
}
