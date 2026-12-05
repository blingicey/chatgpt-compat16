// Scene-level back-fills + Xcode 15 asset-symbol resources (DeveloperToolsSupport.ColorResource/ImageResource).
import SwiftUI
import UIKit
import Darwin

// MARK: - WindowGroup.init(id:title:lazyContent:)  (@usableFromInline, iOS 18 inlined convenience inits call it)

// iOS 16's WindowGroup evaluates its content once, inside init. iOS 18 evaluates `lazyContent` inside the
// scene graph, so @Observable reads there are tracked and the window updates when they change. We emulate
// that: the closure is kept, evaluated with a lazy token active (the Observation bridge records the reads
// against the token), and on change cc_lazy_refresh re-evaluates it and swaps it into the root hosting view.
// resolved at run time: they live in our bundled libswiftObservation (obs_support.c), not in the SDK's
private let ccLazyBeginFn: (@convention(c) (UInt32) -> Void)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_lazy_begin")
    .map { unsafeBitCast($0, to: (@convention(c) (UInt32) -> Void).self) }
private let ccLazyEndFn: (@convention(c) () -> Void)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_lazy_end")
    .map { unsafeBitCast($0, to: (@convention(c) () -> Void).self) }
func _ccObsLazyBegin(_ t: UInt32) { ccLazyBeginFn?(t) }
func _ccObsLazyEnd() { ccLazyEndFn?() }
private let ccSceneCurWeakFn: (@convention(c) () -> UInt64)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_current_weak")
    .map { unsafeBitCast($0, to: (@convention(c) () -> UInt64).self) }
private let ccSceneInvalWeakFn: (@convention(c) (UInt64) -> Void)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_cc_obs_invalidate_weak")
    .map { unsafeBitCast($0, to: (@convention(c) (UInt64) -> Void).self) }

final class CCLazyWindowContent {
    static var all: [UInt32: CCLazyWindowContent] = [:]
    static var next: UInt32 = 1
    let token: UInt32
    let make: () -> AnyView
    let typeName: String
    // the scene-graph attribute evaluating App.body (WindowGroup.init runs inside it). Invalidating it makes
    // SwiftUI re-run App.body -> a fresh WindowGroup with current state -> native window update.
    let sceneAttr: UInt64 = ccSceneCurWeakFn?() ?? 0
    init<C: View>(_ content: @escaping () -> C) {
        token = CCLazyWindowContent.next; CCLazyWindowContent.next += 1
        make = { let v = content(); CCLazyWindowContent.logBranch(v, "refresh"); return AnyView(v) }
        typeName = String(describing: C.self)
        CCLazyWindowContent.all[token] = self
    }
    func evaluate<C>(_ content: () -> C) -> C {
        _ccObsLazyBegin(token); defer { _ccObsLazyEnd() }
        let r = content()
        if !(r is AnyView) { CCLazyWindowContent.logBranch(r, "init") }
        return r
    }
    static func logBranch<V>(_ v: V, _ tag: String) {
        #if targetEnvironment(simulator)
        let branch = Mirror(reflecting: v).children.first.map { c in Mirror(reflecting: c.value).children.first?.label ?? "?" } ?? "-"
        NSLog("[GPTCompat16] lazy eval (%@) branch=%@ type=%@", tag, branch, String(String(describing: V.self).prefix(160)))
        #endif
    }
}

protocol CCRootViewReplacing { func ccReplaceRootAnyView(_ v: AnyView, ifStorageContains name: String) -> Bool }

extension UIHostingController: CCRootViewReplacing {
    func ccReplaceRootAnyView(_ v: AnyView, ifStorageContains name: String) -> Bool {
        guard String(describing: Content.self).hasPrefix("ModifiedContent<AnyView, RootModifier") else { return false }
        var root = rootView
        let replaced: Bool = withUnsafeMutableBytes(of: &root) { raw in
            let slot = raw.baseAddress!.assumingMemoryBound(to: AnyView.self)
            let storage: AnyObject = unsafeBitCast(slot.pointee, to: AnyObject.self)
            guard String(describing: type(of: storage)).contains(name) else { return false }
            slot.pointee = v
            return true
        }
        if replaced { rootView = root }
        return replaced
    }
}

@_cdecl("cc_lazy_refresh")
public func ccLazyRefresh(_ token: UInt32) {
    guard let box = CCLazyWindowContent.all[token] else { return }
    NSLog("[GPTCompat16] lazy refresh token %u sceneAttr=%llx", token, box.sceneAttr)
    if box.sceneAttr != 0 { ccSceneInvalWeakFn?(box.sceneAttr) }
    let view: AnyView = box.evaluate(box.make)
    var n = 0
    for scene in UIApplication.shared.connectedScenes {
        guard let ws = scene as? UIWindowScene else { continue }
        for w in ws.windows {
            if let r = w.rootViewController as? CCRootViewReplacing,
               r.ccReplaceRootAnyView(view, ifStorageContains: box.typeName) { n += 1 }
        }
    }
    NSLog("[GPTCompat16] lazy window content %u refreshed (%d windows)", token, n)
}

extension WindowGroup {
    public init(id: String? = nil, title: Text? = nil, lazyContent: @escaping () -> Content) {
        let box = CCLazyWindowContent(lazyContent)
        NSLog("[GPTCompat16] WindowGroup.init lazy token %u", box.token)
        let content = { box.evaluate(lazyContent) }
        switch (id, title) {
        case let (i?, t?): self.init(t, id: i, content: content)
        case let (i?, nil): self.init(id: i, content: content)
        case let (nil, t?): self.init(t, content: content)
        case (nil, nil): self.init(content: content)
        }
    }
}

// MARK: - asset catalog resources  (aliased: DeveloperToolsSupport.XResource -> GPTCompat16.CCXResource)

public struct CCColorResource: Hashable, @unchecked Sendable {
    let name: String
    let bundle: Bundle
    public init(name: String, bundle: Bundle) { self.name = name; self.bundle = bundle }
}

public struct CCImageResource: Hashable, @unchecked Sendable {
    let name: String
    let bundle: Bundle
    public init(name: String, bundle: Bundle) { self.name = name; self.bundle = bundle }
}

extension Color {
    public init(_ resource: CCColorResource) { self.init(resource.name, bundle: resource.bundle) }
}

extension Image {
    public init(_ resource: CCImageResource) { self.init(resource.name, bundle: resource.bundle) }
}

extension UIColor {
    public convenience init(resource: CCColorResource) {
        self.init(named: resource.name, in: resource.bundle, compatibleWith: nil)!
    }
}

extension UIImage {
    public convenience init(resource: CCImageResource) {
        self.init(named: resource.name, in: resource.bundle, with: nil)!
    }
}

// MARK: - UITraitBridgedEnvironmentKey  (aliased: SwiftUI.UITraitBridgedEnvironmentKey -> GPTCompat16.CCUITraitBridgedEnvironmentKey)
// iOS 16: the value lives only in the SwiftUI environment (no bridging to UIKit traits).

public protocol CCUITraitBridgedEnvironmentKey: EnvironmentKey {
    static func read(from traitCollection: UITraitCollection) -> Value
    static func write(to mutableTraits: inout any CCUIMutableTraits, value: Value)
}

extension EnvironmentValues {
    fileprivate func ccPlainGet<K: EnvironmentKey>(_ k: K.Type) -> K.Value { self[k] }
    fileprivate mutating func ccPlainSet<K: EnvironmentKey>(_ k: K.Type, _ v: K.Value) { self[k] = v }

    public subscript<K>(key: K.Type) -> K.Value where K: CCUITraitBridgedEnvironmentKey {
        get { ccPlainGet(key) }
        set { ccPlainSet(key, newValue) }
    }
}
