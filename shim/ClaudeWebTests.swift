#if targetEnvironment(simulator)
import Foundation
import UIKit
import AuthenticationServices
import SwiftUI

@_silgen_name("cc_web_test_enabled")
private func enableDouble(_ enabled: Bool)
@_silgen_name("cc_web_test_https")
private func testHTTPS() -> Unmanaged<AnyObject>?
@_silgen_name("cc_web_test_reply")
private func sendDouble(_ s: ASWebAuthenticationSession, _ url: NSURL?, _ error: NSError?)
@_silgen_name("cc_web_test_objc")
private func exerciseObjC(_ cb: AnyObject, _ location: NSURL, _ target: NSURL, _ cancel: Bool) -> Int32

// Never call start or open a URL. Drive the real ObjC completion gate
// synchronously and again after cancellation, as a hostile ordering test.
@MainActor final class CCWebDouble {
    static var current: CCWebDouble?
    enum Event { case redirect, user, task, precancel, startDenied, mismatch, blank }
    var event: Event = .redirect
    var ephemeral = false
    var begins = 0, cancels = 0
    var accepted = false
    let target: URL
    weak var session: ASWebAuthenticationSession?
    weak var provider: CCWebCall?
    init(_ target: URL) { self.target = target }

    func begin(_ s: ASWebAuthenticationSession, _ owner: CCWebCall) -> Bool {
        begins += 1
        session = s
        provider = owner
        accepted = s.prefersEphemeralWebBrowserSession == ephemeral &&
                   s.presentationContextProvider === owner && owner.presentationAnchor(for: s) === ccAuthAnchor()
        switch event {
        case .startDenied: return false
        case .task: withUnsafeCurrentTask { $0?.cancel() }; return true
        case .redirect: sendDouble(s, target as NSURL, nil)
        case .user: sendDouble(s, nil, ASWebAuthenticationSessionError(.canceledLogin) as NSError)
        case .mismatch: sendDouble(s, NSURL(string: "fixture-other:wrong"), nil)
        case .blank: sendDouble(s, nil, nil)
        case .precancel: return false
        }
        sendDouble(s, target as NSURL, nil)
        return true
    }

    func cancel(_ s: ASWebAuthenticationSession) {
        cancels += 1
        sendDouble(s, target as NSURL, nil)
    }
}

@_silgen_name("cc_modal_host_done")
func ccModalHostDone()

// Signal completion only after all async modal work and the final report.
@MainActor @_cdecl("cc_selftest_claudeauth")
public func ccClaudeAuthHost() {
    guard getenv("CC_TEST_HOST") != nil else { return }
    let log = CCRoundLog("claudeauth", afterHost: true)
    log.onDone = { ccModalHostDone() }
    Task { @MainActor in
        for _ in 0..<40 {
            if ccAuthAnchor() != nil { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        await ccTestClaudeAuthorization(log)
        await ccTestClaudeWeb(log)
        log.done()
    }
}

@MainActor func ccTestClaudeWeb(_ log: CCRoundLog) async {
    guard let callback = ccWebScheme("fixture-return")?.takeRetainedValue(),
          let https = testHTTPS()?.takeRetainedValue(),
          let origin = URL(string: "https://fixture.invalid/start"),
          let web = URL(string: "https://fixture.invalid/return?code=fixture&state=fixture"),
          let scheme = URL(string: "fixture-return:complete") else {
        log.check(false, "web.fixture", "available", "missing")
        return
    }
    enableDouble(true)
    defer { enableDouble(false); CCWebDouble.current = nil }
    let session = EnvironmentValues().g16_webAuthenticationSession
    for (name, cb, final) in [("scheme",callback,scheme), ("https",https,web)] {
        for cancel in [false, true] {
            let count = exerciseObjC(cb, origin as NSURL, final as NSURL, cancel)
            log.check(count == 1, "web.objc." + name + (cancel ? ".cancel" : ".redirect"),
                      "once and released", "result=\(count)")
        }
        let events: [(CCWebDouble.Event,String)] = [(.redirect,"redirect"),(.user,"user"),(.task,"task"),
            (.precancel,"precancel"),(.startDenied,"start"),(.mismatch,"mismatch"),(.blank,"blank")]
        for (event,label) in events {
            let double = CCWebDouble(final)
            double.event = event
            double.ephemeral = event == .redirect || event == .task
            CCWebDouble.current = double
            let outcome = await Task { @MainActor () -> Bool in
                if event == .precancel { withUnsafeCurrentTask { $0?.cancel() } }
                do {
                    let value = try await session.authenticate(using: origin, callback: cb,
                         preferredBrowserSession: double.ephemeral ? .ephemeral : nil, additionalHeaderFields: [:])
                    return value == final && event == .redirect
                } catch is CancellationError {
                    return event == .task || event == .precancel
                } catch let e as ASWebAuthenticationSessionError {
                    if event == .startDenied { return e.code == .presentationContextInvalid }
                    return (event == .user || event == .blank) && e.code == .canceledLogin
                } catch let e as CocoaError {
                    return event == .mismatch && e.code == .featureUnsupported
                } catch { return false }
            }.value
            await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in
                DispatchQueue.main.async { done.resume() }
            }
            let once = event == .precancel ? double.begins == 0 : double.begins == 1 && double.accepted
            let gone = double.session == nil && double.provider == nil
            log.check(once && gone && outcome && double.cancels == (event == .task ? 1 : 0),
                      "web.swift." + name + "." + label, "expected outcome, once and released",
                      "outcome=\(outcome) once=\(once) released=\(gone) cancels=\(double.cancels)")
        }
    }
    let legacy = CCWebDouble(scheme)
    CCWebDouble.current = legacy
    let result = try? await session.authenticate(using: origin, callbackURLScheme: "fixture-return",
                                                  preferredBrowserSession: .shared)
    log.check(result == scheme && legacy.begins == 1 && legacy.accepted, "web.legacy", "shared preference", "starts=\(legacy.begins)")
    let invalid = CCWebDouble(scheme)
    CCWebDouble.current = invalid
    let bad = try? await session.authenticate(using: origin, callbackURLScheme: "https")
    log.check(bad == nil && invalid.begins == 0, "web.invalid", "no wildcard scheme", "starts=\(invalid.begins)")

    var called = 0
    let sheet = CCWebSheet16(location: origin as NSURL, callback: https) { _,_ in called += 1 }
    let badNames = ["http://fixture.invalid/return","https://other.invalid/return","https://fixture.invalid:444/return",
        "https://fixture.invalid/return//","https://fixture.invalid/%72eturn","https://fixture.invalid/Return",
        "https://%66ixture.invalid/return","https://fixture.invalid./return","https://x@fixture.invalid/return"]
    let accepted = badNames.enumerated().compactMap { index, name -> Int? in
        guard let url = URL(string: name) else { return index }
        return sheet.returning(url, main: true) ? index : nil
    }
    log.check(sheet.returning(web,main:true) && !sheet.returning(web,main:false) && accepted.isEmpty,
              "web.boundary", "only exact top frame", "unexpected indices=\(accepted)")
    let fragment = URL(string: "https://fixture.invalid/return#code=fixture")!
    let mixed = URL(string: "https://fixture.invalid/return?code=x&code=x&state=x#code=fixture")!
    let refusal = URL(string: "https://fixture.invalid/return#error=fixture")!
    let unknown = sheet.initialRequest() != nil && sheet.ready(web, main: true)
        && sheet.ready(fragment, main: true) && !sheet.ready(fragment, main: false)
        && sheet.ready(mixed, main: true) && !sheet.ready(refusal, main: true)
    log.check(unknown, "web.unclassified", "either complete format, wait on refusal", "valid=\(unknown)")
    ccWebHostRoute(https, true)
    sheet.headers(["X-Claude-Apple-State": "fixture"])
    let set = sheet.initialRequest()?.value(forHTTPHeaderField: "X-Claude-Apple-State") == "fixture"
    sheet.headers(["X-Unknown": "fixture"])
    let refused = sheet.initialRequest() == nil
    sheet.stop()
    sheet.stop()
    log.check(set && refused && called == 1, "web.header", "initial request only, once",
              "initial=\(set) refused=\(refused) count=\(called)")
    CCWebDouble.current = nil
    await ccTestWebTrials(log, origin, https, session)
    ccWebHostRoute(https, false)
    guard let anchor = ccAuthAnchor(), let parent = anchor.rootViewController, let scene = anchor.windowScene,
          await ccWebWait(10, { parent.presentedViewController == nil }) else {
        log.check(false, "web.presenter", "free root presenter", "unavailable")
        return
    }
    let host = CCWebModalHost(log: log, anchor: anchor, parent: parent, start: origin, callback: https, expected: web)
    guard await host.navigate() else { return }
    for test in CCWebModalHost.Retry.allCases {
        guard await host.retry(test) else { return }
    }
    await ccWebDeliveryTest(log, scene)
    for test in CCWebModalHost.Gesture.allCases {
        guard await host.interact(test) else { return }
    }
}

@_silgen_name("cc_web_test_present")
private func presentLocalSession(_ session: ASWebAuthenticationSession) -> Bool

// Keep one clock per presentation, including the retry started in a reply.
// All times are relative milliseconds. -1 means the stage was not observed.
@MainActor final class CCWebTiming {
    static var current: CCWebTiming?
    private let origin = DispatchTime.now()
    var elapsed: Int { Int((DispatchTime.now().uptimeNanoseconds - origin.uptimeNanoseconds) / 1_000_000) }
    private var shown = -1, dismiss = -1
    private(set) var loaded = -1
    private(set) var decision = -1, reply = -1
    func presented() { shown = elapsed }
    func loading() { loaded = elapsed }
    func policy() { if decision < 0 { decision = elapsed } }
    func dismissing() { if dismiss < 0 { dismiss = elapsed } }
    func replied() { if reply < 0 { reply = elapsed } }

    // loadHTMLString returning a navigation only means WebKit accepted
    // it. A cold content process can still be starting. Bound each stage
    // independently so even a late response gets a full dismissal window.
    func navigation(cold: Bool) async -> Bool {
        guard await ccWebWait(30, { loaded >= 0 || reply >= 0 }), loaded >= 0 else { return false }
        guard await ccWebWait(cold ? 90 : 45, { decision >= 0 || reply >= 0 }), decision >= 0 else { return false }
        return await ccWebWait(15) { reply >= 0 }
    }
    var report: String {
        "present_ms=\(shown) load_ms=\(loaded) policy_ms=\(decision) dismiss_ms=\(dismiss) reply_ms=\(reply)"
    }
}

@MainActor private func ccWebWait(_ seconds: Double, _ ready: () -> Bool) async -> Bool {
    let deadline = DispatchTime.now() + seconds
    while !ready() {
        if DispatchTime.now() >= deadline { return false }
        try? await Task.sleep(nanoseconds: 50_000_000)
    }
    return true
}

// Keep the original parent for the entire sequence. Never discover a new
// "parent" by walking into a previous sheet while it is being dismissed.
// The Bool from each test means safe to start another case, not test success.
@MainActor private struct CCWebModalHost {
    let log: CCRoundLog
    let anchor: UIWindow
    let parent: UIViewController
    let start: URL
    let callback: AnyObject
    let expected: URL
    var free: Bool {
        anchor.rootViewController === parent && parent.presentedViewController == nil
            && parent.viewIfLoaded?.window === anchor && !parent.isBeingDismissed
    }

    func navigate() async -> Bool {
        let timing = CCWebTiming()
        CCWebTiming.current = timing
        defer { CCWebTiming.current = nil }
        var replies = 0, correct = false, started = false
        let provider = CCWebCall(anchor)
        defer { withExtendedLifetime(provider) {} }
        weak var held: ASWebAuthenticationSession?
        do {
            let reply: CCWebDone = { location,error in
                timing.replied()
                replies += 1
                correct = (location as URL?) == expected && error == nil && free
            }
            if let session = makeWeb(start as NSURL, callback, reply)?.takeRetainedValue() {
                session.presentationContextProvider = provider
                session.prefersEphemeralWebBrowserSession = true
                held = session
                started = presentLocalSession(session)
            }
        } // Drop the caller's reference. A started session owns its UI.
        let received = started ? await timing.navigation(cold: true) : false
        if !received { held?.cancel() }
        let clean = await ccWebWait(15) { free && held == nil && (!started || replies > 0) }
        let release = started && held == nil ? timing.elapsed : -1
        log.check(started && received && correct && replies == 1 && clean, "web.navigation",
                  "in-memory redirect, dismissal and release",
                  "started=\(started) onTime=\(received) correct=\(correct) replies=\(replies) clear=\(free) "
                  + "released=\(held == nil) \(timing.report) release_ms=\(release) total_ms=\(timing.elapsed)")
        return clean
    }

    enum Retry: String, CaseIterable { case retry, refusalRetry, timeoutRetry }
    func retry(_ test: Retry) async -> Bool {
        let one = CCWebTiming()
        var two: CCWebTiming?
        CCWebTiming.current = one
        defer { CCWebTiming.current = nil }
        let refusal = URL(string: "https://fixture.invalid/return?error=fixture")!
        var first = 0, second = 0, started = false, correct = false, cleaning = false
        let retry = CCWebSheet16(location: start as NSURL, callback: callback) { location, error in
            two?.replied()
            second += 1
            correct = error == nil && (location as URL?) == expected && free
        }
        retry.localProbe = true
        let original = CCWebSheet16(location: start as NSURL, callback: callback) { location, error in
            one.replied()
            first += 1
            guard !cleaning, free else { return }
            if test == .refusalRetry {
                guard error == nil, (location as URL?) == refusal else { return }
            } else {
                guard location == nil, error?.userInfo[NSDebugDescriptionErrorKey] != nil else { return }
            }
            // No yield between checking the presenter and starting the retry.
            two = CCWebTiming()
            CCWebTiming.current = two
            started = retry.present(in: anchor, ephemeral: true)
        }
        original.localProbe = true
        original.refuseAfterPresentation = test == .retry
        original.localReturn = test == .refusalRetry ? refusal : nil
        original.settleProbe = test == .timeoutRetry
        let shown = original.present(in: anchor, ephemeral: true)
        let firstOnTime = await ccWebWait(30) { !shown || first > 0 }
        let secondOnTime = started ? await two?.navigation(cold: false) == true : false
        cleaning = true
        if shown && first == 0 { original.stop() }
        if started && second == 0 { retry.stop() }
        let clean = await ccWebWait(15) { free && (!shown || first > 0) && (!started || second > 0) }
        let waited = test != .timeoutRetry || (one.decision >= 0 && one.reply - one.decision >= 4_950)
        let valid = shown && firstOnTime && first == 1 && waited && started && secondOnTime && second == 1 && correct
        log.check(valid && clean, "web." + test.rawValue, "same presenter immediately available",
                  "shown=\(shown) first=\(first) firstOnTime=\(firstOnTime) waited=\(waited) [\(one.report)] "
                  + "started=\(started) second=\(second) secondOnTime=\(secondOnTime) correct=\(correct) "
                  + "[\(two?.report ?? "no retry")] clear=\(free) total_ms=\(one.elapsed)")
        return clean
    }
}

@MainActor private func ccWebDeliveryTest(_ log: CCRoundLog, _ scene: UIWindowScene) async {
    let center = NotificationCenter()
    var disconnected = 0, timedOut = 0
    let lost = CCWebDelivery(center: center) { disconnected += 1 }
    lost.wait(in: scene)
    center.post(name: UIScene.didDisconnectNotification, object: scene)
    let immediate = disconnected == 1
    lost.deliver()
    let missing = CCWebDelivery(center: center) { timedOut += 1 }
    missing.wait(in: scene)
    let deferred = timedOut == 0
    _ = await ccWebWait(4) { timedOut != 0 }
    let recovered = timedOut == 1
    missing.deliver()
    log.check(immediate && deferred && recovered && disconnected == 1 && timedOut == 1,
              "web.dismissFallback", "each exactly once", "lost=\(disconnected) missing=\(timedOut)")
}

// An actual interactive UIKit dismissal, driven locally and reversed after
// the sheet has accepted a result. Exercise UIKit registration and its fallback.
@MainActor final class CCWebInteraction: NSObject, UIViewControllerTransitioningDelegate,
    UIViewControllerAnimatedTransitioning {
    static var current: CCWebInteraction?
    var presented: CCWebSheet16?
    weak var panel: UIViewController?
    var driver: UIPercentDrivenInteractiveTransition?
    var reversed = false, usedFallback = false, suppressCoordinator = false, registered = false
    var replies = 0
    func prepare(_ nav: UIViewController) {
        panel = nav
        nav.modalPresentationStyle = .custom
        nav.transitioningDelegate = self
    }
    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        driver == nil ? nil : self
    }
    func interactionControllerForDismissal(using animator: UIViewControllerAnimatedTransitioning)
        -> UIViewControllerInteractiveTransitioning? { driver }
    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval { 0.3 }
    func animateTransition(using context: UIViewControllerContextTransitioning) {
        let view = context.view(forKey: .from)
        UIView.animate(withDuration: transitionDuration(using: context), animations: {
            view?.transform = CGAffineTransform(translationX: 0, y: 160)
        }) { _ in
            self.reversed = context.transitionWasCancelled
            view?.transform = .identity
            self.driver = nil
            context.completeTransition(!self.reversed)
        }
    }
}

@MainActor private extension CCWebModalHost {
    enum Gesture: String, CaseIterable {
        case cancelFirst
        case reverse = "returnFirst.reverse"
        case coordinated = "returnFirst.heldCoordinator"
        case fallback = "returnFirst.heldFallback"
    }

    func interact(_ test: Gesture) async -> Bool {
        let early = test == .cancelFirst
        let hold = test == .coordinated || test == .fallback
        let timing = CCWebTiming()
        CCWebTiming.current = timing
        let trial = CCWebInteraction()
        trial.suppressCoordinator = test != .coordinated
        CCWebInteraction.current = trial
        defer { CCWebInteraction.current = nil; CCWebTiming.current = nil }
        let call = CCWebCall(anchor)
        var outcome: Bool?, clearOnReply = false, retried = false
        var retryReplies = 0, retryCorrect = false, retryTiming: CCWebTiming?
        let retry = CCWebSheet16(location: start as NSURL, callback: callback) { location, error in
            retryTiming?.replied()
            retryReplies += 1
            retryCorrect = error == nil && (location as URL?) == expected && free
        }
        retry.localProbe = true
        retry.localReturn = expected
        var cleaning = false
        let task = Task { @MainActor in
            do {
                let value = try await call.open(start, callback, true, [:])
                outcome = !early && value == expected
            } catch { outcome = early && error is CancellationError }
            timing.replied()
            clearOnReply = free && trial.panel?.presentingViewController == nil
            guard hold, !cleaning, clearOnReply, outcome == true else { return }
            // Retry on the very first continuation turn, with no intervening
            // yield, even though this task was cancelled after the result.
            CCWebInteraction.current = nil
            retryTiming = CCWebTiming()
            CCWebTiming.current = retryTiming
            retried = retry.present(in: anchor, ephemeral: true)
        }
        _ = await ccWebWait(30) { trial.presented != nil || outcome != nil }
        let label = "web." + test.rawValue
        guard let page = trial.presented, let panel = trial.panel, parent.presentedViewController === panel else {
            cleaning = true
            task.cancel()
            let clean = await ccWebWait(15) { outcome != nil && free }
            log.check(false, label, "panel presented",
                      "page=\(trial.presented != nil) panel=\(trial.panel != nil) clear=\(clean) \(timing.report) total_ms=\(timing.elapsed)")
            return clean
        }

        var ordered = false, heldMS = 0
        if early {
            task.cancel()
            _ = await ccWebWait(5) { call.taskWon != nil }
            ordered = call.taskWon == true && !page.accept(expected, main: true)
        } else {
            let driver = UIPercentDrivenInteractiveTransition()
            trial.driver = driver
            panel.dismiss(animated: true)
            driver.update(0.4)
            try? await Task.sleep(nanoseconds: 100_000_000)
            let began = timing.elapsed
            ordered = panel.isBeingDismissed && page.accept(expected, main: true)
            task.cancel()
            if hold {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                heldMS = timing.elapsed - began
                ordered = ordered && heldMS > 2_000 && panel.isBeingDismissed && trial.replies == 0
                    && parent.presentedViewController === panel && outcome == nil && !retried
            }
            driver.cancel()
        }
        let onTime = await ccWebWait(30) { outcome != nil }
        let retryOnTime = await ccWebWait(30) { !retried || retryReplies > 0 }
        cleaning = true
        if outcome == nil { page.stop() }
        if retried && retryReplies == 0 { retry.stop() }
        let clean = await ccWebWait(15) {
            free && panel.presentingViewController == nil && outcome != nil && (!retried || retryReplies > 0)
        }
        let registration = trial.suppressCoordinator ? (trial.usedFallback && !trial.registered) : trial.registered
        let route = early || (trial.reversed && registration)
        let valid = ordered && outcome == true && onTime && clearOnReply && call.taskWon == early
            && trial.replies == 1 && route && clean && (!hold || (retried && retryOnTime && retryReplies == 1 && retryCorrect))
        log.check(valid, label, "first event wins, reply only on a free presenter",
                  "order=\(ordered) result=\(outcome == true) reversed=\(trial.reversed) fallback=\(trial.usedFallback) "
                  + "clear=\(clearOnReply) replies=\(trial.replies) registered=\(trial.registered) hold_ms=\(heldMS) "
                  + "[\(timing.report)] retry=\(retried) retryReplies=\(retryReplies) retryCorrect=\(retryCorrect) "
                  + "[\(retryTiming?.report ?? "no retry")] clean=\(clean) total_ms=\(timing.elapsed)")
        return clean
    }
}
#endif
