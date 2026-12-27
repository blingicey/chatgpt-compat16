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
@_silgen_name("cc_web_test_unclassified")
private func ccWebHostUnknown(_ cb: AnyObject)

@MainActor final class CCWebTrial: NSObject {
    let notifications = NotificationCenter()
    weak var scene: UIScene?
    @objc dynamic var observedURL: URL?
    static var current: CCWebTrial?
    enum Route: String { case query, fragment, unknown }
    enum Event: String, CaseIterable {
        case response, both, delayed, duplicates, refused, popup, swipe, task, inactive, invalid, disconnect
        case settledRefusal, emptyError, bareError, latePair, queryTimeout, fragmentTimeout
        case queryFirst, fragmentFirst, partialQuery, emptyFragment, duplicateQuery, duplicateFragment
        case fragmentRefusal, redirect, correction, slowLanding, background, cancelWait, overallTimeout
        case field, fieldTerminal, fieldPartial, fieldFrame

        var carriesField: Bool { [.field, .fieldTerminal, .fieldPartial, .fieldFrame].contains(self) }
        var queryOnly: Bool { [.settledRefusal, .emptyError, .bareError, .latePair, .queryTimeout].contains(self) }
        var timeout: Bool { [.queryTimeout, .fragmentTimeout, .overallTimeout].contains(self) }
        var timed: Bool { [.redirect, .correction, .slowLanding, .background, .cancelWait, .overallTimeout].contains(self) }
        var fragmentSample: Bool { [.fragmentFirst, .partialQuery, .duplicateQuery].contains(self) }
        var mixed: Bool { fragmentSample || [.queryFirst, .emptyFragment, .duplicateFragment].contains(self) }
        var hostRoutes: [Route] {
            if mixed || self == .response || self == .both { return [.query, .fragment, .unknown] }
            if self == .settledRefusal { return [.query, .unknown] }
            if self == .fragmentRefusal { return [.unknown] }
            return [self == .delayed || self == .fragmentTimeout || carriesField ? .fragment : .query]
        }
    }
    let event: Event
    let route: Route
    var apple: Bool { route == .fragment }
    private var readFragment: Bool { apple || (route == .unknown && (event.fragmentSample || event == .fragmentRefusal)) }
    var replies = 0
    var starts = 0
    weak var page: CCWebSheet16?
    weak var owner: ASWebAuthenticationSession?
    weak var adapter: AnyObject?
    var valid = true
    var earlyFieldRefusal = false
    var windowWitness = false
    private let started = DispatchTime.now()
    var elapsedMS: UInt64 { (DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000 }
    private var earliest: DispatchTime?
    private var progressMS: UInt64?
    private var watchdogMS: UInt64?
    private var redirectTimer: DispatchSourceTimer?
    var details: String {
        let step = progressMS.map { " progress_ms=\($0)" } ?? ""
        let watchdog = watchdogMS.map { " watchdog_ms=\($0)" } ?? ""
        return "replies=\(replies) starts=\(starts) elapsed_ms=\(elapsedMS)" + step + watchdog
    }
    private func markProgress() {
        if replies == 0 { progressMS = elapsedMS }
    }

    init(_ event: Event, route: Route) {
        self.event = event
        self.route = route
    }

    var start: URL {
        URL(string: event == .refused ? "https://other.invalid/start" : "https://fixture.invalid/start")!
    }
    // Reserved test destination and literal placeholders only. No fixture
    // ever leaves the simulator, reaches a provider or enters a login task.
    private func fixture(_ suffix: String) -> URL { URL(string: "https://fixture.invalid/return/" + suffix)! }
    private let pair = "?code=fixture&state=fixture"
    private let fragment = "#code=fixture"
    private var sample: URL {
        switch event {
        case .queryFirst: return fixture(pair)
        case .fragmentFirst: return fixture(fragment)
        case .partialQuery: return fixture("?code=fixture" + fragment)
        case .emptyFragment: return fixture(pair + "#code=")
        case .duplicateQuery: return fixture(pair + "&code=fixture" + fragment)
        case .duplicateFragment: return fixture(pair + fragment + "&code=fixture")
        default: return cleanup
        }
    }
    var target: URL {
        if event.mixed {
            return readFragment == event.fragmentSample ? sample : fixture(readFragment ? fragment : pair)
        }
        if event == .settledRefusal { return fixture("?error=fixture") }
        if event == .fragmentRefusal { return fixture("?code=fixture#error=fixture") }
        let query = apple && event != .both ? "?local=1" : "?code=fixture&state=fixture"
        if event == .emptyError { return fixture(query + "&error=") }
        if event == .bareError { return fixture(query + "&error") }
        return fixture(query + (apple || event == .both ? "#error=fixture" : ""))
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
            if event == .response && policy == .cancel {
                // Even a synchronous re-entrant cancellation cannot take
                // a complete result between policy and delivery.
                valid = valid && replies == 0 && !page.cancelTask()
            }
        }
        valid = valid && calls == 1
    }

    private func navigate(_ sheet: CCWebSheet16, _ url: URL, finish: Bool) {
        var calls = 0
        sheet.action(URLRequest(url: url), main: true) { policy in
            calls += 1
            valid = valid && policy == .allow
        }
        valid = valid && calls == 1 && replies == 0
        checkPolicy(sheet, url, .allow)
        if finish { sheet.finished(url) }
    }

    // Timers are real main-queue timers; only the overall watchdog in the
    // dedicated dead-result case is shortened in the simulator.
    private func after(_ delay: Double, _ body: @escaping @MainActor (CCWebSheet16) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now()+delay) { [weak self] in
            guard let self, let page = self.page, self.replies == 0 else { return }
            body(page)
        }
    }

    private func bound(_ seconds: Double) {
        after(seconds) { [weak self] _ in
            // On a descheduled simulator both timers may already be due.
            // Production checks expiry one queue turn later so a pending
            // correction wins. Let that check run before test cleanup.
            self?.watchdogMS = self?.elapsedMS
            self?.after(0.25) { [weak self] page in
                self?.valid = false
                page.stop()
            }
        }
    }

    private func timing(_ sheet: CCWebSheet16) {
        let start = DispatchTime.now()
        navigate(sheet, intermediate, finish: event != .slowLanding)
        bound(event == .overallTimeout ? 8 : 12)
        switch event {
        case .redirect, .correction:
            // The second navigation or distinct same-document edit has
            // to invalidate the first candidate's original t=5 deadline.
            let next = fixture("?code=fixture")
            if event == .redirect {
                // Leave the second redirect just 100 ms ahead of expiry.
                // Avoid ordinary asyncAfter coalescing across that boundary.
                let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
                redirectTimer = timer
                timer.setEventHandler { [weak self] in
                    guard let self, let page = self.page, self.replies == 0 else { return }
                    self.navigate(page, next, finish: true)
                    self.markProgress()
                }
                timer.schedule(deadline: start + 4.9, leeway: .milliseconds(1))
                timer.resume()
            } else {
                after(3) { [self] _ in
                    observedURL = next
                    markProgress()
                }
            }
            earliest = start + 5.1
            after(5.2) { [self] _ in observedURL = target }
        case .slowLanding:
            earliest = start + 8
            after(8.1) { [self] page in
                page.finished(intermediate)
                markProgress()
                observedURL = target
            }
        case .background:
            earliest = start + 5.5
            after(0.25) { [self] _ in
                notifications.post(name: UIScene.didEnterBackgroundNotification, object: scene)
            }
            after(5.6) { [self] _ in
                notifications.post(name: UIScene.didActivateNotification, object: scene)
                after(0.2) { [self] _ in
                    markProgress()
                    observedURL = target
                }
            }
        case .cancelWait:
            after(0.2) { [self] page in
                markProgress()
                page.stop()
                valid = valid && replies == 1 && !page.accept(target, main: true)
            }
        case .overallTimeout:
            earliest = start + 5.95
            after(4) { [self] page in
                // Expiry must still occur at t=6 even though a loading
                // redirect invalidated the settled timer at t=4.
                navigate(page, fixture("?code=fixture"), finish: false)
                markProgress()
            }
        default: valid = false; sheet.stop()
        }
    }

    func begin(_ sheet: CCWebSheet16, _ request: URLRequest) {
        starts += 1
        page = sheet
        valid = sheet.fragmentRequired == apple && sheet.queryRequired == (route == .query) && request.url == start
        if event == .task { withUnsafeCurrentTask { $0?.cancel() } }
        DispatchQueue.main.async { [self, weak sheet] in
            guard let sheet else { return }
            switch event {
            case .response:
                // Includes an unclassified direct Window slot-24 call.
                // An isolated refusal must not pre-empt the later pair.
                let other = fixture(apple ? pair : "#error=fixture")
                checkPolicy(sheet, other, .allow)
                sheet.finished(other)
                valid = valid && replies == 0
                checkPolicy(sheet, target, .cancel)
            case .queryFirst, .fragmentFirst, .partialQuery, .emptyFragment, .duplicateQuery, .duplicateFragment:
                valid = valid && !sheet.accept(sample, main: false)
                if sample != target {
                    checkPolicy(sheet, sample, .allow)
                    sheet.finished(sample)
                    valid = valid && replies == 0
                }
                checkPolicy(sheet, target, .cancel)
                // A later complete shape cannot replace the accepted one.
                let late = fixture(readFragment ? pair : fragment)
                valid = valid && replies == 1 && !sheet.accept(late, main: true)
            case .both:
                valid = valid && !sheet.accept(target, main: false)
                sheet.accept(target, main: true)
            case .settledRefusal, .fragmentRefusal, .emptyError, .bareError:
                if route == .unknown && (event == .settledRefusal || event == .fragmentRefusal) {
                    checkPolicy(sheet, target, .allow)
                    earliest = .now()+4.95
                    sheet.finished(target)
                    bound(7)
                    return
                }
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
            case .redirect, .correction, .slowLanding, .background, .cancelWait, .overallTimeout:
                timing(sheet)
                return
            case .queryTimeout, .fragmentTimeout:
                let duplicate = apple ? "#error=x&error=x" : "?code=x&state=x&state=x"
                let same = fixture(duplicate)
                earliest = .now()+4.95
                navigate(sheet, same, finish: true)
                // Repeated notifications and subframes aren't progress.
                after(3) { [self] page in
                    observedURL = same
                    page.action(URLRequest(url: target), main: false) { policy in
                        valid = valid && policy == .allow
                    }
                    markProgress()
                }
                bound(7)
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
        if let earliest, DispatchTime.now() < earliest { return false }
        if (event.timeout || event.timed) && progressMS == nil { return false }
        if case let .success(url) = result {
            if earlyFieldRefusal || url != target { return false }
            guard event.mixed || (event.timed && event != .cancelWait && !event.timeout)
                || (event.queryOnly && !event.timeout)
                || [.response,.both,.delayed,.duplicates,.fieldTerminal,.fragmentRefusal].contains(event)
            else { return false }
            guard app else { return true }
            // Exercise MAIN's pure lookup functions on the actual value
            // returned by the witness. Never call a business continuation.
            func parsed(_ useFragment: Bool) -> Bool {
                ccWebAppParserTrial(url, apple: useFragment, intermediate: intermediate, cleanup: cleanup,
                                    ssoRefusal: event == .settledRefusal, fragmentCode: event.mixed)
            }
            if event == .both { return parsed(true) && parsed(false) }
            return parsed(readFragment)
        }
        guard case let .failure(error) = result else { return false }
        if event == .task { return error is CancellationError }
        let cancelled = [.swipe,.disconnect,.cancelWait].contains(event)
        let refused = event.timeout || [.refused,.popup,.field,.fieldPartial,.fieldFrame].contains(event)
        if app {
            if cancelled {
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
        if cancelled { return e.userInfo[NSDebugDescriptionErrorKey] == nil }
        return refused && e.userInfo[NSDebugDescriptionErrorKey] != nil
    }
}

@MainActor func ccTestWebTrials(_ log: CCRoundLog, _ start: URL, _ cb: AnyObject, _ web: CCWebAuthenticationSession) async {
    for event in CCWebTrial.Event.allCases {
        for route in event.hostRoutes {
            if route == .unknown { ccWebHostUnknown(cb) }
            else { ccWebHostRoute(cb, route == .fragment) }
            let trial = CCWebTrial(event, route: route)
            CCWebTrial.current = trial
            let outcome = await Task { @MainActor () -> Bool in
                do {
                    let value = try await web.authenticate(using: trial.start, callback: cb, preferredBrowserSession: nil,
                            additionalHeaderFields: event.carriesField ? ["X-Claude-Apple-State": "fixture"] : [:])
                    return trial.expected(.success(value), app: false)
                } catch { return trial.expected(.failure(error), app: false) }
            }.value
            let gone = await trial.released()
            CCWebTrial.current = nil
            let suffix = event.hostRoutes.count == 1 ? "" : "." + route.rawValue
            log.check(gone && outcome, "web.policy." + event.rawValue + suffix, "one result and released",
                      "outcome=\(outcome) released=\(gone) \(trial.details)")
        }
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
        for (index, name) in ["sso1", "sso2", "apple", "delegated", "unknown",
                              "swiftSSO", "swiftApple", "unclassified"].enumerated() {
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
                if event.timed && (window || second) { continue }
                if event == .fragmentRefusal && (!window || second) { continue }
                let name = route + "." + event.rawValue
                fputs("[GPTCompat16][pack] asking \(name)\n",stderr)
                // The direct Window slot-24 invocation has no business
                // parent. Do not override the app's consumer classification.
                let trial = CCWebTrial(event, route: second ? .fragment : (window ? .unknown : .query))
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
                fputs("[GPTCompat16][pack] test \(name) \(status) outcome=\(outcome) released=\(released) \(trial.details)\n", stderr)
            }
        }
        fputs("[GPTCompat16][pack] DONE web fail=\(failures)\n", stderr)
    }
}
#endif
