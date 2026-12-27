#if targetEnvironment(simulator)
import UIKit
import SwiftUI
import WebKit
import AuthenticationServices

// Drive the same per-sheet decisions and completion bridge as the browser,
// without starting a system session, fetching a page, or generating credentials.
@_silgen_name("cc_web_test_tag")
private func ccWebTestTag(_ error: UnsafeRawPointer) -> Int32
@_silgen_name("cc_web_test_parent")
private func ccWebTestParent(_ index: Int32) -> Bool

@_silgen_name("cc_web_test_route")
func ccWebHostRoute(_ cb: AnyObject, _ apple: Bool)

@MainActor final class CCWebTrial: NSObject {
    let notifications = NotificationCenter()
    weak var scene: UIScene?
    @objc dynamic var observedURL: URL?
    static var current: CCWebTrial?
    enum Event: String, CaseIterable {
        case response, both, delayed, duplicates, refused, popup, swipe, task, inactive, invalid, disconnect
        case settledRefusal, emptyError, bareError, latePair, queryTimeout, fragmentTimeout
        case field, fieldTerminal, fieldPartial, fieldFrame

        var carriesField: Bool { [.field, .fieldTerminal, .fieldPartial, .fieldFrame].contains(self) }
        var queryOnly: Bool { [.settledRefusal, .emptyError, .bareError, .latePair, .queryTimeout].contains(self) }
        var timeout: Bool { self == .queryTimeout || self == .fragmentTimeout }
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
    private var timeoutFloor: DispatchTime?
    private var repeatedCandidate = false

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
        if event == .settledRefusal { return URL(string: base + "?error=fixture")! }
        let query = apple && event != .both ? "?local=1" : "?code=fixture&state=fixture"
        if event == .emptyError { return URL(string: base + query + "&error=")! }
        if event == .bareError { return URL(string: base + query + "&error")! }
        return URL(string: base + query + (apple || event == .both ? "#error=fixture" : ""))!
    }
    var intermediate: URL { URL(string: "https://fixture.invalid/return?local=1")! }
    var cleanup: URL { URL(string: "https://fixture.invalid/return")! }

    private func checkCancelled(_ page: CCWebSheet16, _ request: URLRequest, main: Bool?) {
        var calls = 0
        page.action(request, main: main) { policy in
            calls += 1
            valid = valid && policy == .cancel && replies == 0
        }
        valid = valid && calls == 1 && replies == 1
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
                // A direct Window slot-24 probe has no business parent.
                // Its unclassified callback must accept either terminal
                // shape. A known consumer still waits for its own shape.
                let wrong = apple ? "?code=fixture&state=fixture" : "#error=fixture"
                let other = URL(string: "https://fixture.invalid/return" + wrong)!
                if windowWitness && !apple {
                    valid = valid && sheet.ready(other, main: true) && !sheet.ready(other, main: false)
                } else {
                    checkPolicy(sheet, other, .allow)
                }
                valid = valid && replies == 0
                checkPolicy(sheet, target, .cancel)
            case .both:
                valid = valid && !sheet.accept(target, main: false)
                sheet.accept(target, main: true)
            case .settledRefusal, .emptyError, .bareError:
                // No subsequent update, stop or navigation error can rescue
                // this case. Return the matched URL to the app as received.
                checkPolicy(sheet, target, .cancel)
                valid = valid && replies == 1
                return
            case .latePair:
                checkPolicy(sheet, intermediate, .allow)
                let earliest = DispatchTime.now() + 0.7
                DispatchQueue.main.asyncAfter(deadline: .now()+0.8) { [weak sheet] in
                    guard sheet != nil else { return }
                    self.valid = self.valid && self.replies == 0 && DispatchTime.now() >= earliest
                    self.observedURL = self.target
                }
                return
            case .queryTimeout, .fragmentTimeout:
                let base = "https://fixture.invalid/return"
                let duplicate = apple ? "#error=x&error=x" : "?code=x&state=x&state=x"
                let conflict = apple ? "#code=x&error=x" : "?code=x&state=x&error=x"
                timeoutFloor = .now()+4.95
                checkPolicy(sheet, URL(string: base + duplicate)!, .allow)
                DispatchQueue.main.asyncAfter(deadline: .now()+3) { [weak sheet] in
                    guard let sheet else { return }
                    self.checkPolicy(sheet, URL(string: base + conflict)!, .allow)
                    self.repeatedCandidate = self.replies == 0
                }
                // A restarted five-second timer would now fire at t=8.
                // Fail and release a stuck test before then.
                DispatchQueue.main.asyncAfter(deadline: .now()+7) { [weak self, weak sheet] in
                    guard let self, let sheet, self.replies == 0 else { return }
                    self.valid = false
                    sheet.stop()
                }
                return
            case .duplicates:
                let ambiguous = apple
                    ? ["#code=&code=x", "#error&error=x", "#code=x&error=x", "#code=&error=x",
                       "#code=x&code=x", "#error=x&error=x", "#code=", "#error"]
                    : ["?code=&code=x&state=x", "?code=x&state=x&state=x", "?code=x&code=x&state=x",
                       "?code&code=x&state=x", "?code=x&state=", "?code=x", "?state=x",
                       "?code=x&state=x&error=x", "?%63ode=x&code=x&state=x"]
                for suffix in ambiguous {
                    checkPolicy(sheet, URL(string: "https://fixture.invalid/return" + suffix)!, .allow)
                }
                valid = valid && replies == 0
                checkPolicy(sheet, target, .cancel)
            case .delayed:
                checkPolicy(sheet, intermediate, .allow)
                valid = valid && replies == 0
                // Three notifications in one turn. Re-reading the property
                // later would see only the last (empty) address.
                observedURL = intermediate
                observedURL = target
                observedURL = cleanup
                DispatchQueue.main.asyncAfter(deadline: .now()+1) { [weak sheet] in sheet?.stop() }
                return
            case .popup:
                checkCancelled(sheet, request, main: nil)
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
            case .field, .fieldTerminal, .fieldPartial, .fieldFrame:
                var next = request
                switch event {
                case .field: next.url = URL(string: "https://other.invalid/next")
                case .fieldPartial: next.url = intermediate
                default: next.url = target
                }
                valid = valid && next.value(forHTTPHeaderField: "X-Claude-Apple-State") == "fixture"
                    && sheet.permitted(request) && !sheet.permitted(next)
                checkCancelled(sheet, next, main: event != .fieldFrame)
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
            if earlyFieldRefusal || url != target { return false }
            if event == .delayed || (event.queryOnly && !event.timeout) {
                return !app || ccWebAppParserTrial(url, apple: apple, intermediate: intermediate, cleanup: cleanup,
                                                   ssoRefusal: event == .settledRefusal)
            }
            return [.response,.both,.duplicates,.fieldTerminal].contains(event)
        }
        guard case let .failure(error) = result else { return false }
        if event == .task { return error is CancellationError }
        if event.timeout {
            guard let timeoutFloor, DispatchTime.now() >= timeoutFloor, repeatedCandidate else { return false }
        }
        let refused = event.timeout || [.refused,.popup,.field,.fieldPartial,.fieldFrame].contains(event)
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
            return refused && tag == 0
        }
        guard let e = error as? ASWebAuthenticationSessionError else { return false }
        if event == .inactive { return e.code == .presentationContextNotProvided }
        if event == .invalid { return e.code == .presentationContextInvalid }
        if e.code != .canceledLogin { return false }
        if event == .swipe || event == .disconnect { return e.userInfo[NSDebugDescriptionErrorKey] == nil }
        return refused && e.userInfo[NSDebugDescriptionErrorKey] != nil
    }
}

@MainActor func ccTestWebTrials(_ log: CCRoundLog, _ start: URL, _ cb: AnyObject, _ web: CCWebAuthenticationSession) async {
    for event in CCWebTrial.Event.allCases {
        let apple = event == .delayed || event == .fragmentTimeout || event.carriesField
        ccWebHostRoute(cb, apple)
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
            let fields = trial.event.carriesField ? ["X-Claude-Apple-State":"fixture"] : [:]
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
        for (index, name) in ["sso1", "sso2", "apple", "delegated", "unknown"].enumerated() {
            let ok = ccWebTestParent(Int32(index))
            if !ok { failures += 1 }
            let status = ok ? "PASS" : "FAIL"
            fputs("[GPTCompat16][pack] test windowParent.\(name) \(status)\n", stderr)
        }
        for (route,window,second) in [("swift24",false,false),("swift32",false,true),
                                      ("window24",true,false),("window32",true,true)] {
            for event in CCWebTrial.Event.allCases {
                if (event.carriesField || event == .fragmentTimeout) && !second { continue }
                if event.queryOnly && second { continue }
                let name = route + "." + event.rawValue
                fputs("[GPTCompat16][pack] asking \(name)\n",stderr)
                let trial = CCWebTrial(event, apple: second)
                trial.windowWitness = window
                trial.earlyFieldRefusal = window && event.carriesField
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
