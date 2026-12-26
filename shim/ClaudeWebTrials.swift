#if targetEnvironment(simulator)
import UIKit
import SwiftUI
import WebKit
import AuthenticationServices

// Drive the same per-sheet decisions and completion bridge as the browser,
// without starting a system session, fetching a page, or generating credentials.
@_silgen_name("cc_web_test_tag")
private func ccWebTestTag(_ error: UnsafeRawPointer) -> Int32

@MainActor final class CCWebTrial: NSObject {
    let notifications = NotificationCenter()
    weak var scene: UIScene?
    @objc dynamic var observedURL: URL?
    static var current: CCWebTrial?
    enum Event: String, CaseIterable {
        case response, both, delayed, refused, popup, swipe, task, inactive, invalid, disconnect, field
    }
    let event: Event
    let apple: Bool
    var replies = 0
    var starts = 0
    weak var page: CCWebSheet16?
    weak var owner: ASWebAuthenticationSession?
    weak var adapter: AnyObject?
    var valid = true
    var earlyFieldRefusal = false
    var windowWitness = false

    init(_ event: Event, apple: Bool) {
        self.event = event
        self.apple = apple
    }

    var start: URL {
        URL(string: event == .refused ? "https://other.invalid/start" : "https://fixture.invalid/start")!
    }
    var target: URL {
        // Isolated non-provider test destinations. The Apple-shaped test is
        // explicitly an error. Do not imitate a successful provider reply.
        let base = "https://fixture.invalid/return/"
        if event == .both || apple { return URL(string: base + "?local=1#error=fixture")! }
        return URL(string: base + "?local=1")!
    }

    private func checkPolicy(_ page: CCWebSheet16, _ url: URL, _ expected: WKNavigationResponsePolicy) {
        var calls = 0
        page.response(url, main: true) { policy in
            calls += 1
            valid = valid && policy == expected
        }
        valid = valid && calls == 1
    }

    func begin(_ sheet: CCWebSheet16, _ request: URLRequest) {
        starts += 1
        page = sheet
        valid = sheet.fragmentRequired == apple && request.url == start
        if event == .task { withUnsafeCurrentTask { $0?.cancel() } }
        DispatchQueue.main.async { [self, weak sheet] in
            guard let sheet else { return }
            switch event {
            case .response:
                if apple {
                    let noFragment = URL(string: "https://fixture.invalid/return?local=1")!
                    checkPolicy(sheet, noFragment, .allow)
                    valid = valid && replies == 0
                }
                checkPolicy(sheet, target, .cancel)
            case .both:
                valid = valid && !sheet.accept(target, main: false)
                sheet.accept(target, main: true)
            case .delayed:
                let partial = URL(string: apple ? "https://fixture.invalid/return?local=1" :
                                           "https://fixture.invalid/return")!
                checkPolicy(sheet, partial, .allow)
                valid = valid && replies == 0
                // A fresh main-queue event after the incomplete response.
                // Only the same URL KVO path used by WKWebView may finish.
                DispatchQueue.main.async { [self] in observedURL = target }
                DispatchQueue.main.asyncAfter(deadline: .now()+1) { [weak sheet] in sheet?.stop() }
                return
            case .popup:
                valid = valid && !sheet.allowedTarget(request, present: false)
            case .swipe:
                let panel = UIPresentationController(presentedViewController: UIViewController(), presenting: nil)
                sheet.presentationControllerDidDismiss(panel)
            case .task:
                // A direct ObjC caller has no Task API. Simulate its cancel
                // after marking the real app witness's task cancelled.
                sheet.stop()
            case .disconnect:
                notifications.post(name: UIScene.didDisconnectNotification, object: scene)
                valid = valid && replies == 1
            case .field:
                var cross = request
                cross.url = URL(string: "https://other.invalid/next")
                var another = request
                another.url = URL(string: "https://fixture.invalid/next")
                valid = valid && request.value(forHTTPHeaderField: "X-Claude-Apple-State") == "fixture"
                    && sheet.permitted(request) && !sheet.permitted(cross) && !sheet.permitted(another)
                _ = sheet.allowedTarget(cross, present: true)
            case .refused, .inactive, .invalid:
                valid = false
                sheet.stop()
            }
            sheet.stop()
            sheet.accept(target, main: true)
        }
    }

    func released() async -> Bool {
        for _ in 0..<10 {
            await Task.yield()
            if page == nil && owner == nil && adapter == nil { break }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        let denied = earlyFieldRefusal || event == .inactive || event == .invalid
        let startCount = denied || event == .refused ? 0 : 1
        let noReply = denied && !(windowWitness && event == .invalid)
        return valid && owner == nil && page == nil && adapter == nil && replies == (noReply ? 0 : 1)
            && starts == startCount
    }

    func expected(_ result: Result<URL,Error>, app: Bool) -> Bool {
        if case let .success(url) = result {
            return [.response,.both,.delayed].contains(event) && url == target
        }
        guard case let .failure(error) = result else { return false }
        if event == .task { return error is CancellationError }
        if app {
            if event == .swipe || event == .disconnect {
                return (error as? CocoaError)?.code == .userCancelled
            }
            let tag = withUnsafeBytes(of: error) { bytes -> Int32 in
                guard bytes.count == MemoryLayout<UnsafeRawPointer>.size else { return -3 }
                return ccWebTestTag(bytes.load(as: UnsafeRawPointer.self))
            }
            if earlyFieldRefusal { return tag == 100 }
            if tag < 0 || tag > 2 {
                let cocoaCancel = (error as? CocoaError)?.code == .userCancelled
                fputs("[GPTCompat16][pack] unexpected web tag=\(tag) userCancel=\(cocoaCancel)\n", stderr)
                return false
            }
            if event == .inactive { return tag == 1 }
            if event == .invalid { return tag == 2 }
            return [.refused,.popup,.field].contains(event) && tag == 0
        }
        guard let e = error as? ASWebAuthenticationSessionError else { return false }
        if event == .inactive { return e.code == .presentationContextNotProvided }
        if event == .invalid { return e.code == .presentationContextInvalid }
        if e.code != .canceledLogin { return false }
        if event == .swipe || event == .disconnect { return e.userInfo[NSDebugDescriptionErrorKey] == nil }
        return [.refused,.popup,.field].contains(event) && e.userInfo[NSDebugDescriptionErrorKey] != nil
    }
}

@MainActor func ccTestWebTrials(_ log: CCRoundLog, _ start: URL, _ cb: AnyObject, _ web: CCWebAuthenticationSession) async {
    for event in CCWebTrial.Event.allCases {
        let apple = event == .delayed || event == .field
        let trial = CCWebTrial(event, apple: apple)
        CCWebTrial.current = trial
        let outcome = await Task { @MainActor () -> Bool in
            do {
                let value = try await web.authenticate(using: trial.start, callback: cb, preferredBrowserSession: nil,
                        additionalHeaderFields: apple ? ["X-Claude-Apple-State": "fixture"] : [:])
                return trial.expected(.success(value), app: false)
            } catch { return trial.expected(.failure(error), app: false) }
        }.value
        let gone = await trial.released()
        CCWebTrial.current = nil
        log.check(gone && outcome, "web.policy." + event.rawValue, "one result and released",
                  "outcome=\(outcome) released=\(gone) replies=\(trial.replies) starts=\(trial.starts)")
    }
}

// A five-word Swift existential, with the real application's two async
// requirement records in slots +24 and +32. No native provider request is sent.
// Both dummy slots reserve their original positions and are never called.
public protocol CCWebWitnessShape {
    func reserveFirst()
    func reserveSecond()
    @MainActor func route(_ url: URL, _ callback: UnsafeRawPointer, _ ephemeral: Bool) async throws -> URL
    @MainActor func route(_ url: URL, _ callback: UnsafeRawPointer, _ ephemeral: Bool,
                          _ fields: [String:String]) async throws -> URL
}

@_silgen_name("cc_web_test_table")
private func ccWebWitnessTable(_ window: Bool) -> UnsafeRawPointer?
@_silgen_name("cc_web_test_window")
private func ccMakeWindowWitness(_ window: UIWindow?) -> Unmanaged<AnyObject>?

private struct CCWebCallbackShape {
    var scheme: String? = nil
    var host = "fixture.invalid"
    var path = "return"
}

@MainActor @inline(never)
private func ccCallWebWitness(_ trial: CCWebTrial, window: Bool, second: Bool) async -> Bool {
    guard let table = ccWebWitnessTable(window), let anchor = ccAuthAnchor(),
          MemoryLayout<CCWebCallbackShape>.size == 48,
          MemoryLayout<any CCWebWitnessShape>.size == 40 else { return false }
    let value: Any
    if window {
        guard let owned = ccMakeWindowWitness(trial.event == .inactive ? nil : anchor) else { return false }
        let windowOwner = owned.takeRetainedValue()
        trial.adapter = windowOwner
        value = windowOwner
    } else {
        value = EnvironmentValues().g16_webAuthenticationSession
    }
    let witness = unsafeBitCast((value, table), to: (any CCWebWitnessShape).self)
    let cb = UnsafeMutablePointer<CCWebCallbackShape>.allocate(capacity: 1)
    cb.initialize(to: CCWebCallbackShape())
    defer { cb.deinitialize(count: 1); cb.deallocate() }
    do {
        let result: URL
        if second {
            let fields = trial.event == .field ? ["X-Claude-Apple-State":"fixture"] : [:]
            result = try await witness.route(trial.start, cb, true, fields)
        } else {
            result = try await witness.route(trial.start, cb, true)
        }
        return trial.expected(.success(result), app: true)
    } catch {
        return trial.expected(.failure(error), app: true)
    }
}

@MainActor @_cdecl("cc_web_app_probe")
public func ccWebAppProbe() {
    guard let mode = getenv("CC_CLAUDE_PROBE"), String(cString: mode) == "web" else { return }
    Task { @MainActor in
        for _ in 0..<80 {
            if ccAuthAnchor() != nil { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        var failures = 0
        for (route,window,second) in [("swift24",false,false),("swift32",false,true),
                                      ("window24",true,false),("window32",true,true)] {
            for event in CCWebTrial.Event.allCases {
                if event == .field && !second { continue }
                let name = route + "." + event.rawValue
                fputs("[GPTCompat16][pack] asking \(name)\n",stderr)
                let trial = CCWebTrial(event, apple: second && !window)
                trial.windowWitness = window
                trial.earlyFieldRefusal = window && event == .field
                CCWebTrial.current = trial
                let outcome = await Task { @MainActor in
                    await ccCallWebWitness(trial, window: window, second: second)
                }.value
                let released = await trial.released()
                CCWebTrial.current = nil
                let ok = outcome && released
                if !ok { failures += 1 }
                let status = ok ? "PASS" : "FAIL"
                fputs("[GPTCompat16][pack] test \(name) \(status) outcome=\(outcome) released=\(released) replies=\(trial.replies) starts=\(trial.starts)\n", stderr)
            }
        }
        fputs("[GPTCompat16][pack] DONE web fail=\(failures)\n", stderr)
    }
}
#endif
