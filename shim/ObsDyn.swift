// Support for the Observation -> SwiftUI bridge (vendor/Observation/obs_support.c): locate the container field of
// SwiftUI's DynamicBody rule, and a simulator self-test of the bridge (CC_OBSTEST).
import SwiftUI
import UIKit
import Observation

@_silgen_name("swift_reflectionMirror_recursiveCount")
private func ccFieldCount(_: Any.Type) -> Int
@_silgen_name("swift_reflectionMirror_recursiveChildMetadata")
private func ccFieldMetadata(_: Any.Type, index: Int, fieldMetadata: UnsafeMutablePointer<CCFieldMeta>) -> Any.Type
@_silgen_name("swift_reflectionMirror_recursiveChildOffset")
private func ccFieldOffset(_: Any.Type, index: Int) -> Int

private struct CCFieldMeta {
    var name: UnsafePointer<CChar>? = nil
    var freeFunc: (@convention(c) (UnsafePointer<CChar>?) -> Void)? = nil
    var isStrong = false
    var isVar = false
}

private var ccDynOffsets: [UnsafeRawPointer: Int] = [:]     // main thread only
private let ccIsSim = getenv("SIMULATOR_DEVICE_NAME") != nil

/// Offset of `_container` (an Attribute<Container>, one UInt32) inside SwiftUI's DynamicBody rule; -1 when
/// `metadata` is any other rule type.
@_cdecl("cc_dynbody_container_offset")
public func cc_dynbody_container_offset(_ metadata: UnsafeRawPointer) -> Int {
    if let o = ccDynOffsets[metadata] { return o }
    let t = unsafeBitCast(metadata, to: Any.Type.self)
    let name = _typeName(t, qualified: true)
    var off = -1
    if name.contains("DynamicBody<") {
        let n = ccFieldCount(t)
        var desc: [String] = []
        for i in 0..<n {
            var fm = CCFieldMeta()
            let ft = ccFieldMetadata(t, index: i, fieldMetadata: &fm)
            let fname = fm.name.map { String(cString: $0) } ?? "?"
            fm.freeFunc?(fm.name)
            let o = ccFieldOffset(t, index: i)
            desc.append("\(fname)@\(o):\(_typeName(ft, qualified: false).prefix(40))")
            if fname == "_container" && MemoryLayout<UInt32>.size == 4 && _typeName(ft, qualified: false).hasPrefix("Attribute<") { off = o }
        }
        if n == 0 { off = 0 }       // no field metadata: the accessor is empty, the container attribute comes first
        if ccIsSim && ccDynOffsets.count < 40 {
            fputs("[GPTCompat16][obs] rule \(name.prefix(150)) size=\(MemoryLayout<Int>.size) fields=[\(desc.joined(separator: ", "))] -> \(off)\n", stderr)
        }
    } else if ccIsSim && ccDynOffsets.count < 40 {
        fputs("[GPTCompat16][obs] rule \(name.prefix(150)) (not forced)\n", stderr)
    }
    ccDynOffsets[metadata] = off
    return off
}

// MARK: - pump: lets the bridge do its AttributeGraph work inside a SwiftUI action (main thread, SwiftUI's update
// lock held, no graph update in progress). cc_obs_pump bumps a counter observed by CCObsPumpView (installed behind
// the window content by CCLazyHost); SwiftUI then runs the view's onChange action, which drains the bridge's queue.

final class CCObsPump: ObservableObject {
    static let shared = CCObsPump()
    @Published var tick = 0
    var views = 0                               // pump views on screen (not published: bookkeeping only)
}

private let ccObsDrainFn: (@convention(c) () -> Void)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_drain")
    .map { unsafeBitCast($0, to: (@convention(c) () -> Void).self) }

struct CCObsPumpView: View {
    @ObservedObject private var pump = CCObsPump.shared
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: pump.tick) { _ in ccObsDrainFn?() }
            .onAppear { pump.views += 1 }
            .onDisappear { pump.views -= 1 }
    }
}

/// 1 when a pump view is on screen and will call _cc_obs_drain; 0 when the caller has to drain by itself.
@_cdecl("cc_obs_pump")
public func cc_obs_pump() -> Int32 {
    let p = CCObsPump.shared
    guard p.views > 0, ccObsDrainFn != nil else { return 0 }
    p.tick &+= 1
    return 1
}

// MARK: - self-test (simulator, CC_OBSTEST=<modes>, e.g. "01")

@available(iOS 17.0, *)
final class CCTModel: Observable {
    let reg = ObservationRegistrar()
    private var _x = 0
    var x: Int {
        get { reg.access(self, keyPath: \.x); return _x }
        set { reg.withMutation(of: self, keyPath: \.x) { _x = newValue } }
    }
}

enum CCTLog {
    static var counts: [String: Int] = [:]
    static var seen: [String: String] = [:]
    static var setS: [String: () -> Void] = [:]
    static var lines: [String] = []
    static func bump(_ k: String, _ v: String = "") { counts[k, default: 0] += 1; seen[k] = v }
    static func emit(_ s: String) {
        lines.append(s)
        fputs("[GPTCompat16][obstest] \(s)\n", stderr)
        let dir = NSTemporaryDirectory() + "cc_out"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? lines.joined(separator: "\n").write(toFile: dir + "/obstest.txt", atomically: true, encoding: .utf8)
    }
}

@available(iOS 17.0, *)
struct CCTStatic: View {                 // no dynamic properties: StaticBody
    let m: CCTModel; let tag: String
    var body: some View { CCTLog.bump(tag + ".static", "x\(m.x)"); return Text("s\(m.x)") }
}
@available(iOS 17.0, *)
struct CCTState: View {                  // @State: DynamicBody
    let m: CCTModel; let tag: String
    @State private var s = 0
    var body: some View {
        CCTLog.bump(tag + ".state", "x\(m.x) s\(s)")
        CCTLog.setS[tag] = { s += 1 }
        return Text("d\(m.x) \(s)")
    }
}
@available(iOS 17.0, *)
struct CCTEnv: View {                    // @Environment: DynamicBody
    let m: CCTModel; let tag: String
    @Environment(\.colorScheme) private var cs
    var body: some View { CCTLog.bump(tag + ".env", "x\(m.x)"); return Text("e\(m.x)") }
}
@available(iOS 17.0, *)
struct CCTLeaf: View {                   // DynamicBody that also receives a plain value from its parent
    let m: CCTModel; let v: Int; let tag: String
    @State private var s = 7
    var body: some View { CCTLog.bump(tag + ".leaf", "x\(m.x) v\(v) s\(s)"); return Text("l\(m.x) \(v)") }
}
@available(iOS 17.0, *)
struct CCTParent: View {                 // StaticBody reading a second model, hands it down as a value
    let m: CCTModel; let m2: CCTModel; let tag: String
    var body: some View { CCTLog.bump(tag + ".parent", "v\(m2.x)"); return CCTLeaf(m: m, v: m2.x, tag: tag) }
}
@available(iOS 17.0, *)
struct CCTRoot: View {
    let m: CCTModel; let m2: CCTModel; let tag: String
    var body: some View {
        CCTLog.bump(tag + ".root")
        return VStack {
            CCTStatic(m: m, tag: tag)
            CCTState(m: m, tag: tag)
            CCTEnv(m: m, tag: tag)
            CCTParent(m: m, m2: m2, tag: tag)
        }
    }
}

@available(iOS 17.0, *)
enum CCTDriver {
    static var windows: [UIWindow] = []
    static let setMode: (@convention(c) (Int32) -> Void)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_set_dyn_mode")
        .map { unsafeBitCast($0, to: (@convention(c) (Int32) -> Void).self) }

    static func start(mode: Int32) {
        let tag = "m\(mode)"
        setMode?(mode)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            CCTLog.emit("mode=\(mode): no window scene"); return
        }
        let m = CCTModel(), m2 = CCTModel()
        let w = UIWindow(windowScene: scene)
        w.frame = CGRect(x: 0, y: 0, width: 220, height: 260)
        w.windowLevel = UIWindow.Level(rawValue: -10)
        w.rootViewController = UIHostingController(rootView: CCTRoot(m: m, m2: m2, tag: tag))
        w.isHidden = false
        windows.append(w)
        var last: [String: Int] = [:]
        let keys = ["root", "static", "state", "env", "parent", "leaf"]
        let snap: (String) -> Void = { step in
            let parts = keys.map { k -> String in
                let c = CCTLog.counts[tag + "." + k] ?? 0
                let d = c - (last[k] ?? 0); last[k] = c
                return "\(k)+\(d)[\(CCTLog.seen[tag + "." + k] ?? "")]"
            }
            CCTLog.emit("mode=\(mode) \(step): " + parts.joined(separator: " "))
        }
        let steps: [(String, () -> Void)] = [
            ("initial", {}),
            ("x+=1 #1", { m.x += 1 }),
            ("x+=1 #2", { m.x += 1 }),
            ("state s+=1", { CCTLog.setS[tag]?() }),
            ("x+=1 #3", { m.x += 1 }),
            ("parent value m2.x+=1", { m2.x += 1 }),
            ("x+=1 #4", { m.x += 1 }),
            ("parent value m2.x+=1 #2", { m2.x += 1 }),
            ("x+=1 #5", { m.x += 1 }),
        ]
        for (i, st) in steps.enumerated() {
            let t = 0.8 + Double(i) * 0.6
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { st.1() }
            DispatchQueue.main.asyncAfter(deadline: .now() + t + 0.45) { snap(st.0) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8 + Double(steps.count) * 0.6 + 0.2) {
            w.isHidden = true; setMode?(0)
            CCTLog.emit("mode=\(mode) done")
        }
    }
}

/// CC_OBSTEST="01": run the test with dyn mode 0, then with mode 1 (one digit per run).
@available(iOS 17.0, *)
@_cdecl("cc_obs_selftest")
public func cc_obs_selftest(_ spec: UnsafePointer<CChar>) {
    let modes = String(cString: spec).compactMap { $0.wholeNumberValue }.map { Int32($0) }
    CCTLog.emit("start modes=\(modes)")
    for (i, mode) in modes.enumerated() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 8.0) { CCTDriver.start(mode: mode) }
    }
}
