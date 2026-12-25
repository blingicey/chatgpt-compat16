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

final class CCLazyWindowContent: ObservableObject {
    static var all: [UInt32: CCLazyWindowContent] = [:]
    static var next: UInt32 = 1
    static var observer: CFRunLoopObserver?
    static var activation: NSObjectProtocol?
    static func watchRepush() {
        guard observer == nil else { return }
        func repair() {
            for b in CCLazyWindowContent.all.values where b.live { b.install() }
        }
        // SwiftUI sometimes puts back its initial AnyView. Restore the live
        // content before the main loop hands the transaction to CoreAnimation.
        let activity = CFRunLoopActivity.beforeWaiting.rawValue
        let next = CFRunLoopObserverCreateWithHandler(nil, activity, true, -1000) { _, _ in repair() }
        observer = next
        CFRunLoopAddObserver(CFRunLoopGetMain(), next, .commonModes)
        // Once more right before CoreAnimation commits (its observer has order 2,000,000, before waiting and
        // on exit): a re-push made by a later observer of the same pass would otherwise be laid out first.
        let late = CFRunLoopObserverCreateWithHandler(nil, activity | CFRunLoopActivity.exit.rawValue, true, 1_999_999) { _, _ in repair() }
        CFRunLoopAddObserver(CFRunLoopGetMain(), late, .commonModes)
        activation = NotificationCenter.default.addObserver(forName: UIScene.didActivateNotification,
            object: nil, queue: .main) { _ in repair() }
        for name in [UIScene.willDeactivateNotification, UIScene.didEnterBackgroundNotification, UIScene.willEnterForegroundNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in repair() }
        }
    }
    let token: UInt32
    let make: () -> AnyView
    let raw: () -> Any
    let typeName: String
    var live = false                     // set once the content changed after init: window shows CCLazyHost
    var installs = 0                     // for the device log: installs and how often the content was built anew.
    var appeared = 0                     // appeared growing with installs = the screen was reset by a re-push
    @Published var generation = 0
    @Published var rebuild = 0           // bumped by cc_root_rebuild: new identity -> whole content rebuilt
    init<C: View>(_ content: @escaping () -> C) {
        token = CCLazyWindowContent.next; CCLazyWindowContent.next += 1
        make = { AnyView(content()) }
        raw = { content() }
        typeName = String(describing: C.self)
        CCLazyWindowContent.all[token] = self
    }
    func evaluate<C>(_ content: () -> C) -> C {
        _ccObsLazyBegin(token); defer { _ccObsLazyEnd() }
        return content()
    }
    // Put CCLazyHost into every window still showing the init-time content. SwiftUI re-pushes the scene's
    // stored (init-time) content now and then, so re-check before committing.
    // The swap relies on private SwiftUI names. Say what was found when no
    // window took it, once, so a device log can tell this from "never asked".
    var missDescribed = false
    func describeMiss() {
        if missDescribed { return }
        var lines = 0, sawRoot = false
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for w in ws.windows where lines < 3 {
                lines += 1
                if w.rootViewController != nil { sawRoot = true }
                let kind = w.rootViewController.map { String(String(reflecting: type(of: $0)).prefix(160)) } ?? "none"
                "lazy window content \(token): not installed, root controller \(kind)".withCString { ccCompatLog($0) }
            }
        }
        // Keep the one report for a pass that has a controller to name.
        if sawRoot { missDescribed = true }
    }
    var missChecks = 0
    func install() {
        var n = 0
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene else { continue }
            for w in ws.windows {
                if let r = w.rootViewController as? CCRootViewReplacing,
                   r.ccReplaceRootAnyView(AnyView(CCLazyHost(box: self)), ifStorageContains: typeName) { n += 1 }
            }
        }
        if n == 0, installs == 0, !missDescribed {
            // Run-loop passes without a first install: look again now and then, not on every pass.
            missChecks += 1
            if missChecks == 1 || (missChecks % 200 == 0 && missChecks <= 2000) { describeMiss() }
        }
        if n > 0 {
            NSLog("[GPTCompat16] lazy window content %u: host installed in %d windows", token, n)
            installs += 1
            if installs <= 30 { "lazy window content \(token): host installed (\(installs)), content appeared \(appeared) times".withCString { ccCompatLog($0) } }
        }
    }
}

struct CCLazyHost: View {
    @ObservedObject var box: CCLazyWindowContent
    var body: some View { box.evaluate(box.make).id(box.rebuild).background(CCObsPumpView().onAppear { box.appeared += 1 }) }
}

protocol CCRootViewReplacing { func ccReplaceRootAnyView(_ v: AnyView, ifStorageContains name: String) -> Bool }

// The iOS 16 scene controller hosts ModifiedContent<AnyView, RootModifier>.
// Preserve its modifier via the public generic fields instead of rebinding
// the first bytes of an arbitrary controller's rootView as an AnyView.
private protocol CCErasedSceneRoot {
    func replacingSceneContent(_ view: AnyView, ifStorageContains name: String) -> Any?
}

extension ModifiedContent: CCErasedSceneRoot where Content == AnyView {
    fileprivate func replacingSceneContent(_ view: AnyView, ifStorageContains name: String) -> Any? {
        guard String(describing: Modifier.self) == "RootModifier" else { return nil }
        let fields = Mirror(reflecting: content).children
        guard let storage = fields.first(where: { $0.label == "storage" })?.value else { return nil }
        let current = String(describing: type(of: storage))
        guard current != "AnyViewStorage<CCLazyHost>", current.contains(name) else { return nil }
        return ModifiedContent(content: view, modifier: modifier)
    }
}

extension UIHostingController: CCRootViewReplacing {
    func ccReplaceRootAnyView(_ v: AnyView, ifStorageContains name: String) -> Bool {
        guard Content.self is CCErasedSceneRoot.Type,
              let root = rootView as? CCErasedSceneRoot,
              let replacement = root.replacingSceneContent(v, ifStorageContains: name) as? Content else { return false }
        rootView = replacement
        return true
    }
}

private var ccRootRebuildPending = false
private var ccRootRebuilds = 0
#if targetEnvironment(simulator)
var ccTestRebuildCount: Int { ccRootRebuilds }
#endif
@_cdecl("cc_root_rebuild")
public func ccRootRebuild() -> Bool {
    // false: an earlier request in this pass already covers this one.
    if ccRootRebuildPending { return false }
    ccRootRebuildPending = true
    DispatchQueue.main.async {
        ccRootRebuildPending = false
        ccRootRebuilds += 1
        if ccRootRebuilds <= 200 { NSLog("[GPTCompat16] root rebuild #%d", ccRootRebuilds); ccStateTrace() }
        for b in CCLazyWindowContent.all.values where b.live { b.rebuild += 1 }
    }
    return true
}

#if targetEnvironment(simulator)
// Simulator artifacts are public. Do not serialize model contents, dictionary
// keys or payloads of associated enum cases. Only report type names and a
// small fixed vocabulary of lifecycle/variant names.
private func ccSceneSummary(_ root: Any, includeTypes: Bool) {
    let states: Set<String> = ["healthCheck", "loggedOut", "loggedIn", "noAuth", "loading",
                               "authenticated", "unauthenticated", "initial", "idle", "ready",
                               "control", "loginWithEmbeddedDisclosuresV2"]
    var budget = includeTypes ? 2500 : 600
    var visited = Set<ObjectIdentifier>()
    var reported = Set<String>()
    func walk(_ value: Any, depth: Int) {
        guard depth > 0 && budget > 0 else { return }
        budget -= 1
        let type = Swift.type(of: value)
        if type == String.self || type == Data.self || type == URL.self { return }
        let mirror = Mirror(reflecting: value)
        switch mirror.displayStyle {
        case .collection, .dictionary, .set: return
        case .class:
            if !visited.insert(ObjectIdentifier(value as AnyObject)).inserted { return }
        default: break
        }
        let name = String(describing: type)
        if mirror.displayStyle == .enum && (name == "RootViewModelState" || name == "NoAuthLaunchVariant") {
            let first = mirror.children.first
            let label = first?.label ?? (first == nil ? String(describing: value) : "")
            let status = states.contains(label) ? label : "other"
            if name == "RootViewModelState" {
                NSLog("[GPTCompat16][state] _state: %@.%@", String(reflecting: type), status)
                if !includeTypes { budget = 0; return }
            } else if includeTypes {
                NSLog("[GPTCompat16][lazydump] %@.%@", name, status)
            }
        } else if includeTypes && (name.hasSuffix("ViewModel") || name.contains("NoAuth") || name.contains("WelcomeAccessFlow")),
                  reported.insert(name).inserted {
            NSLog("[GPTCompat16][lazydump] %@", String(name.prefix(150)))
        }
        for child in mirror.children {
            if budget == 0 { break }
            walk(child.value, depth: depth - 1)
        }
    }
    walk(root, depth: includeTypes ? 17 : 12)
}
#endif

@_cdecl("cc_lazy_dump")
public func ccLazyDump() {
    #if targetEnvironment(simulator)
    for box in CCLazyWindowContent.all.values { ccSceneSummary(box.raw(), includeTypes: true) }
    #endif
}

func ccStateTrace() {
    #if targetEnvironment(simulator)
    for box in CCLazyWindowContent.all.values { ccSceneSummary(box.raw(), includeTypes: false) }
    #endif
}

@_cdecl("cc_lazy_refresh")
public func ccLazyRefresh(_ token: UInt32) {
    guard let box = CCLazyWindowContent.all[token] else { return }
    box.generation += 1
    if !box.live {
        box.live = true
        box.install()
        CCLazyWindowContent.watchRepush()
    }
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
        // A non-failable convenience initializer cannot delegate to UIKit's
        // failable named constructor on a miss. Probe the same immutable
        // catalog first, preserving dynamic colors on the normal path.
        guard UIColor(named: resource.name, in: resource.bundle, compatibleWith: nil) != nil else {
            self.init(white: 0, alpha: 0)
            return
        }
        self.init(named: resource.name, in: resource.bundle, compatibleWith: nil)!
    }
}

extension UIImage {
    public convenience init(resource: CCImageResource) {
        // Keep the named initializer for valid assets (notably vector glyphs,
        // resizable images and variants selected by trait collection).
        guard UIImage(named: resource.name, in: resource.bundle, with: nil) != nil else {
            self.init()
            return
        }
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
