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

private func ccField(_ type: Any.Type, index: Int) -> (String, Int, Any.Type) {
    var fm = CCFieldMeta()
    let fieldType = ccFieldMetadata(type, index: index, fieldMetadata: &fm)
    defer { fm.freeFunc?(fm.name) }
    let name = fm.name.map { String(cString: $0) } ?? "?"
    return (name, ccFieldOffset(type, index: index), fieldType)
}

func ccObservedFields(_ type: Any.Type) -> [(String, Int, Any.Type)] {
    let n = ccFieldCount(type)
    guard n > 0 && n < 4096 else { return [] }
    return (0..<n).map { ccField(type, index: $0) }
}

private var ccDynOffsets: [UnsafeRawPointer: Int] = [:]     // main thread only
private var ccAdaptorRules = Set<UnsafeRawPointer>()
private let ccIsSim = getenv("SIMULATOR_DEVICE_NAME") != nil

private var ccReportedLayout = false
private func ccCheckDynLayout(_ dynamic: Bool, _ offset: Int) {
    if dynamic && offset < 0 && !ccReportedLayout {
        ccReportedLayout = true
        ccCompatLog("obs layout dynamic=1 supported=0")
    }
}
// The same for the view and controller adaptors: without the known input they keep the ordinary invalidation.
private var ccReportedAdaptors = 0
private func ccCheckAdaptorLayout(_ name: String, _ offset: Int) {
    guard offset != 0, name.contains("RepresentableAdaptor<"), ccReportedAdaptors < 3 else { return }
    ccReportedAdaptors += 1
    ccCompatLog("obs layout adaptor=1 supported=0 \(name.prefix(120))")
}
#if targetEnvironment(simulator)
@_cdecl("cc_obs_test_layout_warning")
public func ccTestLayoutWarning() { ccCheckDynLayout(true, -1) }
#endif

/// Offset of a rule's primary Attribute input. Unknown layouts and rules
/// needing no additional change signal receive only ordinary invalidation.
@_cdecl("cc_dynbody_container_offset")
public func cc_dynbody_container_offset(_ metadata: UnsafeRawPointer) -> Int {
    if let o = ccDynOffsets[metadata] { return o }
    let t = unsafeBitCast(metadata, to: Any.Type.self)
    let name = _typeName(t, qualified: true)
    var off = -1
    let outer = name.split(separator: "<", maxSplits: 1).first ?? ""
    let swiftUI = outer.hasPrefix("SwiftUI.")
    let dynamic = swiftUI && outer.hasSuffix(".DynamicBody")
    let canvas = swiftUI && outer.hasSuffix(".CanvasDisplayList")
    let representable = outer == "SwiftUI.PlatformViewChild"
    let timeline = (outer == "(extension in SwiftUI):SwiftUI.TimelineView" || outer == "SwiftUI.TimelineView")
        && name.hasSuffix(".UpdateFilter")
    let sheet = swiftUI && outer.hasSuffix(".HostPreferencesTransform")
        && name.hasSuffix("<SwiftUI.SheetPreference.Key>")
    if !(t is AnyClass) && (dynamic || canvas || representable || timeline || sheet) {
        let n = ccFieldCount(t)
        var desc: [String] = []
        guard n > 0 && n <= 32 else { ccCheckDynLayout(dynamic, -1); ccDynOffsets[metadata] = -1; return -1 }
        for i in 0..<n {
            let (fname, o, ft) = ccField(t, index: i)
            let input = _typeName(ft, qualified: true)
            if ccIsSim { desc.append("\(fname)@\(o):\(input.prefix(90))") }
            guard input.hasPrefix("AttributeGraph.Attribute<"), o >= 0, o % 4 == 0 else { continue }
            if dynamic && fname == "_container" && o == 0 { off = o }
            // Sheet content uses the preference transform as its input.
            // No other host preference or arbitrary closure is eligible.
            if sheet && fname == "_transform" && o == 0 &&
                input == "AttributeGraph.Attribute<(inout SwiftUI.SheetPreference.Key.Value) -> ()>" { off = o }
            // The three other iOS 16 rules check for a changed input
            // before re-evaluating their user-provided closures. Confirm
            // the field's generic type. Never redirect a graph output or
            // an unrelated input such as its environment or transaction.
            guard fname == "_view" else { continue }
            if canvas && o == 4 && input.hasPrefix("AttributeGraph.Attribute<SwiftUI.Canvas<") { off = o }
            if timeline && o == 0 && input.hasPrefix("AttributeGraph.Attribute<SwiftUI.TimelineView<") { off = o }
            if representable && o == 0 && input.hasPrefix("AttributeGraph.Attribute<SwiftUI.") &&
                _typeName(ft, qualified: false).hasPrefix("Attribute<PlatformViewRepresentableAdaptor<") { off = o }
            // The controller adaptor owns the same _view input as the view
            // adaptor. A plain invalidation leaves updateUIViewController stale.
            if representable && o == 0 &&
                input.hasPrefix("AttributeGraph.Attribute<SwiftUI.PlatformViewControllerRepresentableAdaptor<") { off = o }
        }
        if ccIsSim && (ccDynOffsets.count < 40 || !dynamic) {
            fputs("[GPTCompat16][obs] rule \(name.prefix(230)) fields=[\(desc.joined(separator: ", "))] -> \(off)\n", stderr)
        }
    } else if ccIsSim && ccDynOffsets.count < 40 {
        fputs("[GPTCompat16][obs] rule \(name.prefix(150)) (not forced)\n", stderr)
    }
    if representable && off == 0 { ccAdaptorRules.insert(metadata) }
    if representable { ccCheckAdaptorLayout(name, off) }
    ccCheckDynLayout(dynamic, off)
    ccDynOffsets[metadata] = off
    return off
}

// Only a verified PlatformViewChild input is eligible for replacement of
// registrations. A property read alone need not mean that a View.body ran.
@_cdecl("cc_obs_adaptor_rule")
public func ccObsAdaptorRule(_ metadata: UnsafeRawPointer) -> Int32 {
    if ccDynOffsets[metadata] == nil {
        let type = unsafeBitCast(metadata, to: Any.Type.self)
        guard _typeName(type, qualified: true).hasPrefix("SwiftUI.PlatformViewChild<") else { return 0 }
        _ = cc_dynbody_container_offset(metadata)
    }
    return ccAdaptorRules.contains(metadata) ? 1 : 0
}

// MARK: - pump: lets the bridge do its AttributeGraph work inside a SwiftUI action (main thread, SwiftUI's update
// lock held, no graph update in progress). cc_obs_pump bumps a counter observed by CCObsPumpView (installed behind
// the window content by CCLazyHost); SwiftUI then runs the view's onChange action, which drains the bridge's queue.

final class CCObsPump: ObservableObject {
    static let shared = CCObsPump()
    @Published var tick = 0
    var views = 0                               // pump views on screen (not published: bookkeeping only)
    #if targetEnvironment(simulator)
    var testOffscreen = false
    #endif
}

private let ccObsDrainFn: (@convention(c) () -> Void)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_drain")
    .map { unsafeBitCast($0, to: (@convention(c) () -> Void).self) }

struct CCObsPumpView: View {
    @ObservedObject private var pump = CCObsPump.shared
    var body: some View {
        Color.clear.frame(width: 0, height: 0)
            .onChange(of: pump.tick) { _ in ccObsDrainFn?() }
            .onAppear { pump.views += 1; ccObsDrainFn?() }   // an action as well: take what was queued before the view existed
            .onDisappear { pump.views -= 1 }
    }
}

// A separate root stays mounted when a presentation covers the app's
// root controller. The view is transparent and cannot intercept input.
private var ccPumpHost: UIHostingController<CCObsPumpView>?
private func ccEnsurePump() {
    // A foreground scene that is not active yet (launch, a system alert on top) renders and runs actions too.
    func foreground(_ s: UIWindowScene?) -> Bool { s?.activationState == .foregroundActive || s?.activationState == .foregroundInactive }
    if let w = ccPumpHost?.viewIfLoaded?.window, !w.isHidden, foreground(w.windowScene) { return }
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.filter { foreground($0) }
    let windows = (scenes.filter { $0.activationState == .foregroundActive } + scenes.filter { $0.activationState != .foregroundActive })
        .flatMap { $0.windows }.filter { !$0.isHidden && $0.rootViewController != nil }
    guard let w = windows.first(where: { $0.isKeyWindow }) ?? windows.first(where:{ $0.windowLevel == .normal }) else { return }
    ccPumpHost?.viewIfLoaded?.removeFromSuperview()
    let host = UIHostingController(rootView: CCObsPumpView())
    host.view.frame = CGRect(x:0,y:0,width:1,height:1)
    host.view.isUserInteractionEnabled = false
    host.view.accessibilityElementsHidden = true
    host.view.backgroundColor = .clear
    w.addSubview(host.view)
    ccPumpHost = host
}

/// Return zero while no pump can run. The caller retries the same batch.
@_cdecl("cc_obs_pump")
public func cc_obs_pump() -> Int32 {
    let p = CCObsPump.shared
    #if targetEnvironment(simulator)
    if p.testOffscreen { return 0 }
    #endif
    ccEnsurePump()
    guard p.views > 0, ccObsDrainFn != nil else { return 0 }
    p.tick &+= 1
    return 1
}

// MARK: - self-test (simulator, CC_OBSTEST=<modes>, e.g. "01")

#if targetEnvironment(simulator)
func ccObsTestStats(sweep: Bool = false) -> [UInt] {
    var values = [UInt](repeating: 0, count: 6)
    if let fn = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_test_stats") {
        unsafeBitCast(fn, to: (@convention(c) (UnsafeMutablePointer<UInt>, Int32) -> Void).self)(&values, sweep ? 1 : 0)
    }
    return values
}

@available(iOS 17.0, *)
final class CCTModel: Observable {
    let reg = ObservationRegistrar()
    private let lock = NSLock()
    private var _x = 0
    var x: Int {
        get { reg.access(self, keyPath: \.x); lock.lock(); defer { lock.unlock() }; return _x }
        set { reg.withMutation(of: self, keyPath: \.x) { lock.lock(); _x = newValue; lock.unlock() } }
    }
}

enum CCTLog {
    static var counts: [String: Int] = [:]
    static var seen: [String: String] = [:]
    static var setS: [String: () -> Void] = [:]
    static var inBody: (() -> Void)?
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
        _ = m.x // subscribe before the in-body write
        if let mutate = CCTLog.inBody { CCTLog.inBody = nil; mutate() }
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
struct CCTPair: View {
    let m: CCTModel; let m2: CCTModel; let tag: String
    @State private var flag = false
    var body: some View {
        let result = "x\(m.x) v\(m2.x)"
        CCTLog.bump(tag + ".pair", result)
        return Text(verbatim: result).opacity(flag ? 0.5 : 1)
    }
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
            CCTPair(m: m, m2: m2, tag: tag)
            CCObsPumpView()
        }
    }
}

@available(iOS 17.0, *)
enum CCTDriver {
    static let setMode: (@convention(c) (Int32) -> Int32)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_set_dyn_mode")
        .map { unsafeBitCast($0, to: (@convention(c) (Int32) -> Int32).self) }

    static func start(mode: Int32, completion: @escaping () -> Void) {
        let tag = "m\(mode)"
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            CCTLog.emit("mode=\(mode): no window scene"); completion(); return
        }
        let previousMode = setMode?(mode) ?? 1
        let before = ccObsTestStats()
        let m = CCTModel(), m2 = CCTModel()
        let w = UIWindow(windowScene: scene)
        w.frame = CGRect(x: 0, y: 0, width: 220, height: 260)
        w.windowLevel = UIWindow.Level(rawValue: -10)
        w.rootViewController = UIHostingController(rootView: CCTRoot(m: m, m2: m2, tag: tag))
        w.isHidden = false
        var last: [String: Int] = [:]
        let keys = ["root", "static", "state", "env", "parent", "leaf", "pair"]
        var stale: [String] = []
        let snap: (Int, String) -> Void = { index, step in
            let parts = keys.map { k -> String in
                let c = CCTLog.counts[tag + "." + k] ?? 0
                let d = c - (last[k] ?? 0); last[k] = c
                return "\(k)+\(d)[\(CCTLog.seen[tag + "." + k] ?? "")]"
            }
            let x = [0, 1, 2, 2, 3, 3, 4, 4, 5, 6, 7, 8][index]
            let v = index >= 7 ? 2 : (index >= 5 ? 1 : 0)
            let s = index == 11 ? 2 : (index >= 3 ? 1 : 0)
            let expected = ["static": "x\(x)", "state": "x\(x) s\(s)", "env": "x\(x)", "parent": "v\(v)",
                            "leaf": "x\(x) v\(v) s7", "pair": "x\(x) v\(v)"]
            for (key, value) in expected where CCTLog.seen[tag + "." + key] != value {
                stale.append("\(index).\(key)")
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
            ("background", { DispatchQueue.global().async { m.x = 6 } }),
            // Two simultaneous dependency writes must not cancel out
            // the container change for the view reading both models.
            ("offscreen", {
                CCObsPump.shared.testOffscreen = true
                m.x = 7; m2.x = 2
                DispatchQueue.main.asyncAfter(deadline:.now()+0.08) { CCObsPump.shared.testOffscreen = false }
            }),
            ("body", {
                CCObsPump.shared.testOffscreen = false
                CCTLog.inBody = { m.x = 8 }
                CCTLog.setS[tag]?()
            }),
        ]
        // Initial graph construction can occupy the main queue past multiple
        // deadlines. Measure each mutation once, 400 ms after it ran. Keep
        // subsequent steps, teardown and the next mode relative to that sample.
        let began = DispatchTime.now().uptimeNanoseconds
        func elapsed() -> UInt64 { (DispatchTime.now().uptimeNanoseconds - began) / 1_000_000 }
        var samples: [UInt64] = []
        func finish() {
            CCTLog.inBody = nil
            CCTLog.setS[tag] = nil
            CCObsPump.shared.testOffscreen = false
            w.isHidden = true; w.rootViewController = nil; w.windowScene = nil
            _ = setMode?(previousMode)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                let delta = zip(ccObsTestStats(sweep: true), before).map { Int($0.0) - Int($0.1) }
                let delivered = delta[0] > 0 && delta[1] == 0
                let ok = stale.isEmpty && delivered && delta[2] >= 4 && delta[3] == 0
                // The negative control must still deliver static updates.
                let control = delivered && !stale.contains { $0.hasSuffix(".static") }
                let verdict = mode == 0 ? (control ? "control" : "FAIL") : (ok ? "PASS" : "FAIL")
                CCTLog.emit("mode=\(mode) samples_ms=\(samples) total_ms=\(elapsed())")
                CCTLog.emit("mode=\(mode) done \(verdict) pump=\(delta[0]) direct=\(delta[1]) checked=\(delta[2]) orphans=\(delta[3]) root=\(delta[4]) stale=\(stale)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { completion() }
            }
        }
        func run(_ index: Int) {
            let step = steps[index]
            step.1()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                samples.append(elapsed())
                snap(index, step.0)
                if index + 1 < steps.count {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { run(index + 1) }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { finish() }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { run(0) }
    }
}

/// CC_OBSTEST="01": control and DynamicBody. Append "s" for the 20 s stream.
@available(iOS 17.0, *)
@_cdecl("cc_obs_selftest")
public func cc_obs_selftest(_ spec: UnsafePointer<CChar>) {
    let modes = String(cString: spec).compactMap { $0.wholeNumberValue }.filter { $0 <= 1 }.map { Int32($0) }
    // When several self-tests share a process, presenting a sheet can
    // pause transactions for other windows. Allow a separate time slot.
    let after = getenv("CC_OBS_AFTER").map { min(120, max(0, Int(atoi($0)))) } ?? 0
    let start = DispatchTime.now() + Double(after)
    CCTLog.emit("start modes=\(modes) after=\(after)")
    let stream = String(cString: spec).contains("s")
    func runMode(_ index: Int) {
        if index < modes.count {
            CCTDriver.start(mode: modes[index]) { runMode(index + 1) }
        } else if stream {
            DispatchQueue.main.async { CCObsStream.start() }
        }
    }
    DispatchQueue.main.asyncAfter(deadline: start) { runMode(0) }
}
#endif
