// Minimal libswiftSynchronization for iOS 16: only what ChatGPT links (Mutex / _Cell metadata).
// The app inlines all Mutex operations (@_alwaysEmitIntoClient / @_transparent) and only needs the
// type metadata accessors + nominal descriptors, so the layout must match the stdlib's @frozen one:
//   _Cell<V>          : storage exactly like V            (stdlib: @_rawLayout(like: V, movesAsLike))
//   _MutexHandle      : _Cell<os_unfair_lock>             (4 bytes, align 4)
//   Mutex<V>          : { handle: _MutexHandle, value: _Cell<V> }
// NOTE: declared Copyable on purpose. The real types are ~Copyable, but the iOS 16 Swift runtime
// cannot instantiate generic types whose signature has inverted (~Copyable) requirements — a
// mangled-name lookup of Mutex<T> returned NULL. Layout is identical; the app never copies them.
import Darwin

@frozen
public struct _Cell<Value> {
    @usableFromInline internal var _storage: Value
    @inlinable public init(_ v: Value) { _storage = v }
}

@frozen
public struct _MutexHandle {
    @usableFromInline let value: _Cell<os_unfair_lock>
    @inlinable public init() { value = _Cell(os_unfair_lock()) }
}

@frozen
public struct Mutex<Value> {
    @usableFromInline let handle = _MutexHandle()
    @usableFromInline let value: _Cell<Value>
    @inlinable public init(_ initialValue: Value) { value = _Cell(initialValue) }
}

extension Mutex: @unchecked Sendable {}
