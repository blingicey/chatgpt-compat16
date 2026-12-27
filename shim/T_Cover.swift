#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import MapKit

// Each case has a concrete root up to the observation boundary. Changing the
// published input leaves the tree identity intact. An empty branch must detach
// the first UIKit witness before another witness can qualify as a remount.
@MainActor final class CoverInput: ObservableObject {
    @Published var revision: Int? = nil
    weak var attached: UIView?
    var creates = 0
    var removes = 0
    weak var child: UIView?
    var childCreates = 0
    var childRemoves = 0
    var checks = [Int: Bool]()
    func require(_ revision: Int, _ condition: Bool) {
        checks[revision] = (checks[revision] ?? true) && condition
    }
}

private struct CoverStamp: UIViewRepresentable {
    let input: CoverInput
    let revision: Int
    func makeCoordinator() -> CoverInput { input }
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        input.creates += 1
        input.attached = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { view.tag = revision + 1 }
    static func dismantleUIView(_ view: UIView, coordinator: CoverInput) {
        coordinator.removes += 1
    }
}

@MainActor struct CoverCase {
    let id: String
    let make: @MainActor (Int, CoverInput) -> AnyView
    init<V: View>(_ id: String, @ViewBuilder content: @escaping @MainActor (Int, CoverInput) -> V) {
        self.id = id
        make = { revision, input in
            AnyView(content(revision, input).background(CoverStamp(input: input, revision: revision)))
        }
    }
}

private struct CoverRoot: View {
    @ObservedObject var input: CoverInput
    let build: @MainActor (Int, CoverInput) -> AnyView
    var body: some View {
        if let value = input.revision { build(value, input) }
    }
}

@MainActor func coverRun(_ name: String, _ cases: [CoverCase]) {
    let log = CCRoundLog(name, afterHost: true, timeout: 75)
    let input = CoverInput()
    var index = 0
    let root = CoverRoot(input: input) { n, p in cases[index].make(n, p) }
    _ = log.host(root, staged: true) { window in
        var made = 0, removed = 0, childMade = 0, childRemoved = 0, firstMount = 0
        let steps: [Int?] = [0, 1, nil, 2, nil]
        @MainActor func next(_ step: Int) {
            // CCRoundLog hides its window on deadline. Do not queue further
            // checks against a discarded hierarchy after the failure.
            guard !window.isHidden else { return }
            guard index < cases.count else { log.done(); return }
            let id = cases[index].id
            if step == 0 {
                made = input.creates
                removed = input.removes
                childMade = input.childCreates
                childRemoved = input.childRemoves
                input.checks.removeAll()
                log.trace("begin \(id)")
            }
            let value = steps[step]
            input.revision = value
            @MainActor func verify(_ remaining: Int) {
                guard !window.isHidden else { return }
                window.layoutIfNeeded()
                let view = input.attached
                let current = input.creates - made
                let detached = input.removes - removed
                let live = view?.window === window && view?.bounds.isEmpty == false
                let matches: Bool
                if let n = value {
                    matches = live && view?.tag == n + 1 && current == (step == 3 ? 2 : 1)
                } else {
                    matches = view?.window == nil && detached == (step == 2 ? 1 : 2)
                }
                let map = id == "map" ? CCRoundLog.find(MKMapView.self, in: window) : nil
                let mapOK = id != "map" || (value == nil ? map == nil : (map?.window === window && map?.bounds.isEmpty == false))
                let childCount = input.childCreates - childMade
                let childGone = input.childRemoves - childRemoved
                let needsChild = ["nativeInputs", "inputs", "nativeVisual", "nativeSwitch", "visual"].contains(id)
                var childOK = true
                if needsChild {
                    if let n = value {
                        childOK = input.child?.window === window && input.child?.tag == n + 1 &&
                                  childCount - childGone == 1 &&
                                  (step != 1 || childCount == firstMount) &&
                                  (step != 3 || childCount > firstMount)
                    } else {
                        childOK = input.child?.window == nil && childCount == childGone && childCount > 0
                    }
                }
                if (!matches || !mapOK || !childOK) && remaining > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { verify(remaining - 1) }
                    return
                }
                let needsValue = ["containerKey", "inputs", "nativeInputs", "environment", "sdkEnvironment", "platform", "controller", "values", "map", "borderShape"].contains(id)
                let reported = !needsValue || (value.map { input.checks[$0] == true } ?? true)
                if step == 0 { firstMount = childCount }
                let valid = matches && childOK && mapOK && reported && !input.checks.values.contains(false)
                log.check(valid, "\(id).\(step)", "attached, updated, detached, reattached, detached",
                          "live=\(live) tag=\(view?.tag ?? -1) made=\(current) removed=\(detached) values=\(input.checks.count) map=\(map != nil) child=\(childCount)/\(childGone) ok=\(childOK)")
                if step == steps.count - 1 { index += 1; next(0) }
                else { next(step + 1) }
            }
            let delay = ["nativeVisual", "nativeSwitch", "visual"].contains(id) ? 0.28 : 0.10
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { verify(35) }
        }
        next(0)
    }
}

// A standalone SwiftUI scene, selected only by the fixture before UIApplicationMain.
// Exercise WindowGroup.init(lazyContent:) itself, not a synthetic root box.
@MainActor private enum CoverWindow {
    static let input = CoverInput()
    static var ready: (@convention(c) () -> Void)?
}
private struct CoverWindowContent: View {
    @ObservedObject var input: CoverInput
    var body: some View {
        VStack {
            Text("A")
            if let n = input.revision {
                Text(verbatim: "\(n)").background(CoverStamp(input: input, revision: n))
            }
        }
        .onAppear {
            CoverWindow.ready?()
        }
    }
}
private struct CoverApp: App {
    var body: some Scene {
        WindowGroup(id: nil, title: nil, lazyContent: {
            CoverWindowContent(input: CoverWindow.input)
        })
    }
}

@MainActor @_cdecl("cc_cover_app_main")
public func ccCoverAppMain(_ ready: @escaping @convention(c) () -> Void) {
    CoverWindow.ready = ready
    CoverApp.main()
}

@MainActor @_cdecl("cc_selftest_coverwindow")
public func cc_selftest_coverwindow() {
    let log = CCRoundLog("coverwindow", timeout: 20)
    let input = CoverWindow.input
    let values: [Int?] = [0, 1, nil, 2, nil]
    @MainActor func step(_ i: Int) {
        guard i < values.count else { log.done(); return }
        input.revision = values[i]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            let view = input.attached
            let ok: Bool
            if let n = values[i] {
                ok = view?.window != nil && view?.bounds.isEmpty == false && view?.tag == n+1 &&
                     input.creates == (n == 2 ? 2 : 1)
            } else {
                ok = view?.window == nil && input.removes == (i == 2 ? 1 : 2)
            }
            let called = CCLazyWindowContent.all.values.contains { $0.inits > 0 && $0.typeName.contains("CoverWindowContent") }
            log.check(called && ok, "window.\(i)", "lazy scene and expected attachment",
                      "called=\(called) made=\(input.creates) removed=\(input.removes)")
            step(i + 1)
        }
    }
    step(0)
}

@MainActor private var coverSDKBody: (@MainActor (Int, @escaping @MainActor (Bool) -> Void) -> AnyView)?

@_silgen_name("cc_cover_install_client")
@MainActor public func ccCoverInstallClient(
    _ build: @escaping @MainActor (Int, @escaping @MainActor (Bool) -> Void) -> AnyView) {
    coverSDKBody = build
}

@MainActor @_cdecl("cc_selftest_coverclient")
public func cc_selftest_coverclient() {
    guard let build = coverSDKBody else {
        let log = CCRoundLog("coverclient")
        log.check(false, "entry", "linked Swift client", "absent")
        log.done()
        return
    }
    coverRun("coverclient", [
        CoverCase("sdkEnvironment") { n, p in
            build(n) { ok in p.require(n, ok) }
        }
    ])
}
#endif
