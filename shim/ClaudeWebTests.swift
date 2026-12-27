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

// Independent fixture group. The WebKit process and both modal
// transitions have their own bounded wait. No regular group deadline changes.
@MainActor @_cdecl("cc_selftest_claudeauth")
public func ccClaudeAuthHost() {
    guard getenv("CC_TEST_HOST") != nil else { return }
    let log = CCRoundLog("claudeauth", afterHost: true)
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
    let fragment = URL(string: "https://fixture.invalid/return#error=fixture")!
    let mixed = URL(string: "https://fixture.invalid/return?code=x&code=x&state=x#error=fixture")!
    let unknown = sheet.initialRequest() != nil && sheet.ready(web, main: true)
        && sheet.ready(fragment, main: true) && !sheet.ready(fragment, main: false)
        && !sheet.ready(mixed, main: true)
    log.check(unknown, "web.unclassified", "initial and both terminal formats", "valid=\(unknown)")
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
    let nav = await localWebNavigation(origin, https, web)
    log.check(nav, "web.navigation", "in-memory redirect and dismissal", "finished=\(nav)")
    await ccWebRetryTest(log, origin, https, web, refusal: nil)
    let refusal = URL(string: "https://fixture.invalid/return?error=fixture")!
    await ccWebRetryTest(log, origin, https, web, refusal: refusal)
    await ccWebInteractionTest(log, origin, https, web)
}

@_silgen_name("cc_web_test_present")
private func presentLocalSession(_ session: ASWebAuthenticationSession) -> Bool

// Exercise the same UI and navigation delegate, with no provider, no network
// connection and a bounded wait. The test document contains only a redirect.
@MainActor private func localWebNavigation(_ start: URL, _ callback: AnyObject, _ expected: URL) async -> Bool {
    guard let anchor = ccAuthAnchor() else { return false }
    var replies = 0, passed = false
    let provider = CCWebCall(anchor)
    defer { withExtendedLifetime(provider) {} }
    weak var held: ASWebAuthenticationSession?
    do {
        let reply: CCWebDone = { location,error in
            replies += 1
            passed = (location as URL?) == expected && error == nil
        }
        guard let session = makeWeb(start as NSURL, callback, reply)?.takeRetainedValue() else { return false }
        session.presentationContextProvider = provider
        session.prefersEphemeralWebBrowserSession = true
        held = session
        guard presentLocalSession(session) else { return false }
        // Drop the caller's reference now. A started session owns its UI.
    }
    for _ in 0..<150 {
        if replies > 0 { break }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }
    if replies == 0 { held?.cancel(); return false }
    for _ in 0..<15 {
        if held == nil { break }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }
    return passed && replies == 1 && held == nil
}
// Refuse a popup *after* UIKit presentation. The reply starts another
// sheet on the same anchor, in the same call stack, without yielding.
@MainActor private func ccWebRetryTest(_ log: CCRoundLog, _ start: URL, _ callback: AnyObject,
                                       _ expected: URL, refusal: URL?) async {
    let label = refusal == nil ? "web.retry" : "web.refusalRetry"
    guard let anchor = ccAuthAnchor(), let root = anchor.rootViewController, let scene = anchor.windowScene else {
        log.check(false, label, "anchor", "missing")
        return
    }
    var parent = root
    while let child = parent.presentedViewController { parent = child }
    var first = 0, second = 0, started = false, correct = false
    let retry = CCWebSheet16(location: start as NSURL, callback: callback) { location, error in
        second += 1
        correct = error == nil && (location as URL?) == expected && parent.presentedViewController == nil
    }
    retry.localProbe = true
    let original = CCWebSheet16(location: start as NSURL, callback: callback) { location, error in
        first += 1
        guard parent.presentedViewController == nil else { return }
        if let refusal {
            guard error == nil, (location as URL?) == refusal else { return }
        } else {
            guard location == nil, error?.userInfo[NSDebugDescriptionErrorKey] != nil else { return }
        }
        started = retry.present(in: anchor, ephemeral: true)
    }
    original.localProbe = true
    original.refuseAfterPresentation = refusal == nil
    original.localReturn = refusal
    let shown = original.present(in: anchor, ephemeral: true)
    for _ in 0..<160 {
        if second > 0 || !shown || (first > 0 && !started) { break }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }
    original.stop()
    retry.stop()
    log.check(shown && first == 1 && started && second == 1 && correct,
              label, "same anchor immediately available",
              "shown=\(shown) first=\(first) started=\(started) second=\(second) correct=\(correct)")

    if refusal != nil { return }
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
    for _ in 0..<40 {
        if timedOut != 0 { break }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }
    let recovered = timedOut == 1
    missing.deliver()
    log.check(immediate && deferred && recovered && disconnected == 1 && timedOut == 1,
              "web.dismissFallback", "each exactly once", "lost=\(disconnected) missing=\(timedOut)")
}

// An actual interactive UIKit dismissal, driven locally and reversed after
// the sheet has accepted a result. Suppress only coordinator registration.
@MainActor final class CCWebInteraction: NSObject, UIViewControllerTransitioningDelegate,
    UIViewControllerAnimatedTransitioning {
    static var current: CCWebInteraction?
    var presented: CCWebSheet16?
    weak var panel: UIViewController?
    var driver: UIPercentDrivenInteractiveTransition?
    var reversed = false, usedFallback = false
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

@MainActor private func ccWebInteractionTest(_ log: CCRoundLog, _ start: URL, _ callback: AnyObject,
                                             _ expected: URL) async {
    guard let anchor = ccAuthAnchor(), var parent = anchor.rootViewController else {
        log.check(false, "web.order", "anchor", "missing")
        return
    }
    while let child = parent.presentedViewController { parent = child }
    for early in [true, false] {
        let trial = CCWebInteraction()
        CCWebInteraction.current = trial
        defer { CCWebInteraction.current = nil }
        let call = CCWebCall(anchor)
        let task = Task { @MainActor () -> Bool in
            do {
                let value = try await call.open(start, callback, true, [:])
                return !early && value == expected
            } catch { return early && error is CancellationError }
        }
        for _ in 0..<100 where trial.presented == nil { try? await Task.sleep(nanoseconds: 50_000_000) }
        let label = early ? "web.cancelFirst" : "web.returnFirst.reverse"
        guard let page = trial.presented, let panel = trial.panel,
              parent.presentedViewController === panel else {
            task.cancel()
            log.check(false, label, "panel presented", "missing")
            return
        }
        var ordered = true
        if early {
            task.cancel()
            for _ in 0..<50 where call.taskWon == nil { try? await Task.sleep(nanoseconds: 20_000_000) }
            ordered = !page.accept(expected, main: true)
        } else {
            let driver = UIPercentDrivenInteractiveTransition()
            trial.driver = driver
            panel.dismiss(animated: true)
            driver.update(0.4)
            try? await Task.sleep(nanoseconds: 100_000_000)
            ordered = panel.isBeingDismissed && page.accept(expected, main: true)
            task.cancel()
            driver.cancel()
            try? await Task.sleep(nanoseconds: 600_000_000)
            ordered = ordered && trial.reversed && trial.usedFallback && trial.replies == 0
                && parent.presentedViewController === panel && !panel.isBeingDismissed
            try? await Task.sleep(nanoseconds: 1_800_000_000)
        }
        let outcome = await task.value
        let clear = parent.presentedViewController == nil && panel.presentingViewController == nil
        log.check(ordered && outcome && clear && call.taskWon == early && trial.replies == 1,
                  label, "first event wins, one reply and free presenter",
                  "order=\(ordered) result=\(outcome) reversed=\(trial.reversed) fallback=\(trial.usedFallback) clear=\(clear) replies=\(trial.replies)")
    }
}
#endif
