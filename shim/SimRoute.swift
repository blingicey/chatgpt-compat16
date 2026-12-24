// Simulator-only Swift helpers for shim/SimRoute.m (route diagnostics / UI automation, see there).
// Not compiled into the device build.
#if targetEnvironment(simulator)
import Foundation
import UIKit

@_silgen_name("cc_route_log_c") private func ccRouteLogC(_ s: UnsafePointer<CChar>)
@_silgen_name("cc_route_instances")
private func ccRouteInstancesC(_ cls: UnsafeRawPointer?, _ out: UnsafeMutablePointer<UnsafeRawPointer?>, _ max: Int32) -> Int32

private func ccRouteLog(_ s: String) { s.withCString { ccRouteLogC($0) } }

private func ccClip(_ s: String, _ n: Int) -> String {
    let flat = s.replacingOccurrences(of: "\n", with: " ")
    return flat.count > n ? String(flat.prefix(n)) + "..." : flat
}

// MARK: thrown errors

// `box` is the SwiftError box handed to the runtime's _swift_willThrow hook: on Apple platforms an
// `any Error` existential is exactly that one pointer.
@_cdecl("cc_route_describe_error")
public func ccRouteDescribeError(_ box: UnsafeRawPointer) -> UnsafeMutablePointer<CChar>? {
    let obj = Unmanaged<AnyObject>.fromOpaque(box).takeUnretainedValue()
    let err = unsafeBitCast(obj, to: Error.self)
    return strdup(ccClip("\(type(of: err)) [\(err._domain) \(err._code)]", 240))
}

// typed throw (swift_willThrowTypedImpl): the value is stored inline, `type` is its metadata
@_cdecl("cc_route_describe_typed")
public func ccRouteDescribeTyped(_ value: UnsafeRawPointer, _ type: UnsafeRawPointer) -> UnsafeMutablePointer<CChar>? {
    let t = unsafeBitCast(type, to: Any.Type.self)
    // Values can include server data. Log types only.
    return strdup(ccClip("\(t)", 240))
}

// MARK: live objects of the app (heap scan by class name, then Mirror)

private func ccRouteInstances(_ name: String, max: Int = 8) -> [AnyObject] {
    guard let cls = NSClassFromString(name) else { return [] }
    var buf = [UnsafeRawPointer?](repeating: nil, count: max)
    let n = buf.withUnsafeMutableBufferPointer {
        ccRouteInstancesC(unsafeBitCast(cls, to: UnsafeRawPointer.self), $0.baseAddress!, Int32(max))
    }
    var out: [AnyObject] = []
    for i in 0..<Int(n) { if let p = buf[i] { out.append(Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue()) } }
    return out
}

private func ccCaseName(_ v: Any) -> String {
    let m = Mirror(reflecting: v)
    if m.displayStyle == .enum, let c = m.children.first, let l = c.label { return l }
    return ccClip(String(describing: v), 80)
}

private func ccUnwrap(_ v: Any) -> Any? {
    let m = Mirror(reflecting: v)
    guard m.displayStyle == .optional else { return v }
    guard let c = m.children.first else { return nil }
    return ccUnwrap(c.value)
}

private var ccRootVM: AnyObject?
private var ccRootVMMissing = false
private var ccLastState = ""
private var ccLastScan = 0.0

// called every 50 ms on the main thread: logs RootViewModel._state transitions
@_cdecl("cc_route_poll_state")
public func ccRoutePollState() {
    if ccRootVM == nil {
        let now = CFAbsoluteTimeGetCurrent()
        if now - ccLastScan < 0.25 { return }
        ccLastScan = now
        if NSClassFromString("ChatGPT.RootViewModel") == nil {
            if !ccRootVMMissing { ccRootVMMissing = true; ccRouteLog("[state] class ChatGPT.RootViewModel not registered yet") }
            return
        }
        ccRootVM = ccRouteInstances("ChatGPT.RootViewModel", max: 2).first
        if ccRootVM == nil { return }
        ccRouteLog("[state] RootViewModel instance found")
    }
    guard let vm = ccRootVM, let st = Mirror(reflecting: vm).descendant("_state") else { return }
    let s = ccCaseName(st)
    if s != ccLastState {
        ccRouteLog("[state] \(ccLastState.isEmpty ? "-" : ccLastState) -> \(s)")
        ccLastState = s
    }
}

@_cdecl("cc_route_dump")
public func ccRouteDump(_ cls: UnsafePointer<CChar>, _ depth: Int32, _ path: UnsafePointer<CChar>) -> Int32 {
    let name = String(cString: cls)
    let objs = ccRouteInstances(name, max: 4)
    var out = ""
    // Diagnostic artifacts are public. Only list field names and types,
    // never the underlying strings, credentials, URLs or account records.
    for (i, o) in objs.enumerated() {
        out += "\(name)#\(i)\n"
        var remaining = 240
        func visit(_ value: Any, _ level: Int) {
            if level >= min(depth, 5) || remaining <= 0 { return }
            let m = Mirror(reflecting: value)
            guard m.displayStyle == .class || m.displayStyle == .struct || m.displayStyle == .enum else { return }
            for field in m.children.prefix(40) where remaining > 0 {
                remaining -= 1
                let typeName = String(reflecting: type(of: field.value))
                out += String(repeating: " ", count: level) + (field.label ?? "-") + " \(typeName.prefix(120))\n"
                if !typeName.hasPrefix("Swift.") && !typeName.hasPrefix("Foundation.") {
                    visit(field.value, level+1)
                }
            }
        }
        visit(o, 0)
    }
    try? out.write(toFile: String(cString: path), atomically: true, encoding: .utf8)
    return Int32(objs.count)
}

// call:<Class>/<prop.path>  — invoke a stored closure of the first live instance (argument-less closures only)
@_cdecl("cc_route_call")
public func ccRouteCall(_ cls: UnsafePointer<CChar>, _ prop: UnsafePointer<CChar>) -> Int32 {
    guard let o = ccRouteInstances(String(cString: cls), max: 2).first else { return -1 }
    var v: Any = o
    for p in String(cString: prop).split(separator: ".") {
        guard let n = Mirror(reflecting: v).descendant(String(p)), let u = ccUnwrap(n) else {
            ccRouteLog("[call] no value at '\(p)' in \(type(of: v))")
            return -2
        }
        v = u
    }
    ccRouteLog("[call] value type: \(type(of: v))")
    if let f = v as? () -> Void { f(); return 1 }
    if let f = v as? @Sendable () -> Void { f(); return 2 }
    if let f = v as? @MainActor () -> Void { Task { @MainActor in f() }; return 3 }
    if let f = v as? @MainActor @Sendable () -> Void { Task { @MainActor in f() }; return 4 }
    if let f = v as? () async -> Void { Task { @MainActor in await f() }; return 5 }
    if let f = v as? @Sendable () async -> Void { Task { @MainActor in await f() }; return 6 }
    if let f = v as? @MainActor () async -> Void { Task { @MainActor in await f() }; return 7 }
    if let f = v as? @MainActor @Sendable () async -> Void { Task { @MainActor in await f() }; return 8 }
    return 0
}
#endif
