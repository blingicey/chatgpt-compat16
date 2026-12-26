import AuthenticationServices
import Foundation
import UIKit
import WebKit

typealias CCWebDone = @convention(block) (NSURL?, NSError?) -> Void
@_silgen_name("cc_web_session_create")
func makeWeb(_ url: NSURL, _ callback: AnyObject, _ block: @escaping CCWebDone) -> Unmanaged<ASWebAuthenticationSession>?
@_silgen_name("cc_web_scheme_create")
func ccWebScheme(_ scheme: NSString) -> Unmanaged<AnyObject>?
@_silgen_name("cc_web_send_headers")
private func sendHeaders(_ session: ASWebAuthenticationSession, _ headers: NSDictionary) -> Bool

// +208b7e0 in this build distinguishes a refusal (an AS cancellation with
// a reason) from an ordinary cancellation (no reason). No request details.
func ccWebRefused() -> NSError {
    NSError(domain: ASWebAuthenticationSessionError.errorDomain,
            code: ASWebAuthenticationSessionError.Code.canceledLogin.rawValue,
            userInfo: [NSDebugDescriptionErrorKey: "Unsupported browser route"])
}

extension CCWebAuthenticationSession {
    public func authenticate(using url: URL, callbackURLScheme: String,
                             preferredBrowserSession: BrowserSession? = nil) async throws -> URL {
        guard let callback = ccWebScheme(callbackURLScheme as NSString)?.takeRetainedValue() else {
            throw CocoaError(.featureUnsupported)
        }
        return try await authenticate(using: url, callback: callback,
                                      preferredBrowserSession: preferredBrowserSession, additionalHeaderFields: [:])
    }

    // Keep the app's async ABI (including the compiler-emitted Tu) without
    // naming a 17.4-only ObjC class in Swift on the old deployment target.
    @_silgen_name("$s31_AuthenticationServices_SwiftUI03WebA7SessionV12authenticate5using8callback016preferredBrowserF022additionalHeaderFields10Foundation3URLVAK_So05ASWebaF8CallbackCAC0kF0VSgSDyS2SGtYaKF")
    public func authenticate(using url: URL, callback: AnyObject, preferredBrowserSession: BrowserSession?,
                             additionalHeaderFields: [String: String]) async throws -> URL {
        try Task.checkCancellation()
        #if targetEnvironment(simulator)
        let candidate = CCWebTrial.current?.event == .inactive ? nil : ccAuthAnchor()
        #else
        let candidate = ccAuthAnchor()
        #endif
        guard let window = candidate else {
            throw ASWebAuthenticationSessionError(.presentationContextNotProvided)
        }
        let call = CCWebCall(window)
        #if targetEnvironment(simulator)
        CCWebTrial.current?.adapter = call
        #endif
        return try await call.open(url, callback, preferredBrowserSession?.isEphemeral ?? false, additionalHeaderFields)
    }
}

@MainActor final class CCWebCall: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let window: UIWindow
    private var current: ASWebAuthenticationSession?
    private var result: CheckedContinuation<URL, Error>?

    init(_ anchor: UIWindow) { window = anchor; super.init() }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window }

    func open(_ location: URL, _ callback: AnyObject, _ ephemeral: Bool, _ headers: [String: String]) async throws -> URL {
        defer { withExtendedLifetime(self) {} }
        return try await withTaskCancellationHandler(operation: {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let done: CCWebDone = { [weak self] value, error in
                    Task { @MainActor in
                        if let error { self?.finish(.failure(error)) }
                        else if let value { self?.finish(.success(value as URL)) }
                        else { self?.finish(.failure(ASWebAuthenticationSessionError(.canceledLogin))) }
                    }
                }
                guard let session = makeWeb(location as NSURL, callback, done)?.takeRetainedValue() else {
                    continuation.resume(throwing: ccWebRefused())
                    return
                }
                current = session
                result = continuation
                session.presentationContextProvider = self
                session.prefersEphemeralWebBrowserSession = ephemeral
                guard sendHeaders(session, headers as NSDictionary) else {
                    finish(.failure(ccWebRefused()))
                    return
                }
                #if targetEnvironment(simulator)
                if let test = CCWebDouble.current {
                    if !test.begin(session, self) { finish(.failure(ASWebAuthenticationSessionError(.presentationContextInvalid))) }
                    return
                }
                #endif
                if !session.start() {
                    finish(.failure(ASWebAuthenticationSessionError(.presentationContextInvalid)))
                }
            }
        }, onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError()), cancelling: true) }
        }, isolation: MainActor.shared)
    }

    private func finish(_ value: Result<URL,Error>, cancelling: Bool = false) {
        guard let session = current, let result else { return }
        current = nil
        self.result = nil
        session.presentationContextProvider = nil
        if cancelling {
            #if targetEnvironment(simulator)
            if let test = CCWebDouble.current { test.cancel(session) } else { session.cancel() }
            #else
            session.cancel()
            #endif
        }
        result.resume(with: value)
    }
}

// There is no public HTTPS callback matcher in the 16.x system browser.
// The only embedded route is a user-visible, isolated WebKit sheet for the
// application's own HTTPS return target. No script bridge, cookie access,
// DOM reads, trust override, request tracing or background presentation.
@MainActor @objc(CCWebSheet16) final class CCWebSheet16: NSObject, WKNavigationDelegate,
    UIAdaptivePresentationControllerDelegate {
    private let location: URL
    private let callback: AnyObject
    private var completion: CCWebDone?
    private var initialHeaders: [String:String] = [:]
    private var browser: WKWebView?
    private var sheet: UINavigationController?
    // A started session can outlive its caller. Root it outside the sheet
    // until a terminal event, including teardown of the presenting scene.
    private static var sessions: [ObjectIdentifier: ASWebAuthenticationSession] = [:]
    private weak var originScene: UIWindowScene?
    private var observerCenter = NotificationCenter.default
    private var locationChange: NSKeyValueObservation?
    private(set) var fragmentRequired = false
    @objc(holdSession:) func hold(_ owner: ASWebAuthenticationSession) {
        if completion != nil { Self.sessions[ObjectIdentifier(self)] = owner }
        #if targetEnvironment(simulator)
        CCWebTrial.current?.owner = owner
        #endif
    }
    private var started = false
    #if targetEnvironment(simulator)
    @objc var localProbe = false
    #endif

    @objc(initWithLocation:callback:completion:)
    init(location: NSURL, callback: AnyObject, completion: @escaping CCWebDone) {
        self.location = location as URL
        self.callback = callback
        self.completion = completion
        super.init()
    }

    @objc(setAdditionalHeaderFields:)
    func headers(_ fields: [String:String]) { if !started { initialHeaders = fields } }

    static func transport(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.isEmpty == false &&
            url.user == nil && url.password == nil && (url.port == nil || url.port == 443)
    }

    func initialRequest() -> URLRequest? {
        guard ccWebHTTPSCallback(callback), Self.transport(location),
              let host = location.host?.lowercased() else { return nil }
        var allowed = ["claude.ai", "auth.claude.com", "applinks.claude.ai"]
        #if targetEnvironment(simulator)
        allowed.append("fixture.invalid")
        #endif
        guard allowed.contains(host) else { return nil }
        // ProviderBrowserPage supplies fields only for a same-origin
        // handoff. Recheck this even if other clients use the overload.
        guard initialHeaders.isEmpty || ccWebSameOrigin(callback, location as NSURL) else { return nil }
        var request = URLRequest(url: location)
        // Only this optional first-party handoff header was found in MAIN.
        // Never add it to subsequent navigations or synthesize its value.
        for (key,value) in initialHeaders {
            guard key.lowercased() == "x-claude-apple-state",
                  value.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            request.setValue(value, forHTTPHeaderField: key)
        }
        return request
    }

    @objc(presentIn:ephemeral:)
    func present(in window: UIWindow, ephemeral: Bool) -> Bool {
        #if targetEnvironment(simulator)
        let presenter = CCWebTrial.current?.event == .invalid ? nil : window.rootViewController
        #else
        let presenter = window.rootViewController
        #endif
        guard !started, let scene = window.windowScene, scene.activationState == .foregroundActive,
              !window.isHidden, var parent = presenter else { return false }
        while let other = parent.presentedViewController { parent = other }
        guard parent.viewIfLoaded?.window === window, !parent.isBeingDismissed else { return false }
        started = true
        fragmentRequired = ccWebFragmentConsumer(callback) || !initialHeaders.isEmpty
        let request = initialRequest()
        initialHeaders.removeAll()
        originScene = scene
        #if targetEnvironment(simulator)
        if let trial = CCWebTrial.current {
            observerCenter = trial.notifications
            trial.scene = scene
        }
        #endif
        observerCenter.addObserver(self, selector: #selector(disconnected),
                                               name: UIScene.didDisconnectNotification, object: scene)
        guard let request else {
            DispatchQueue.main.async { [weak self] in self?.refuse() }
            return true
        }
        #if targetEnvironment(simulator)
        if let trial = CCWebTrial.current {
            watch(trial, path: \.observedURL)
            trial.begin(self, request)
            return true
        }
        if let mode = getenv("CC_CLAUDE_PROBE"), String(cString: mode) == "web" { return false }
        #endif
        let config = WKWebViewConfiguration()
        // Never share the app's ordinary browsing profile. Shared Safari
        // cookies are not available through WebKit on the 16.x systems.
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        let content = UIViewController()
        content.view = web
        content.title = location.host
        content.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel,
                                                                   target: self, action: #selector(stop))
        let nav = CCWebPanel(rootViewController: content)
        nav.lost = { [weak self] in self?.stop() }
        browser = web
        sheet = nav
        // No DOM access. Only the observed main-frame URL is eligible for
        // a same-document return. The delegate also checks action/response.
        watch(web, path: \.url)
        parent.present(nav, animated: true) { [weak self, weak web] in
            guard let web, self?.browser === web else { return }
            #if targetEnvironment(simulator)
            if self?.localProbe == true {
                // In-memory top-level redirect. Refuse all traffic before
                // asking WebKit to retrieve any resource.
                web.loadHTMLString("<meta http-equiv='refresh' content='0;url=https://fixture.invalid/return?local=1'>", baseURL: nil)
                return
            }
            #endif
            if web.load(request) == nil { self?.end(nil, CocoaError(.featureUnsupported)) }
        }
        guard nav.presentingViewController != nil else {
            locationChange?.invalidate()
            locationChange = nil
            observerCenter.removeObserver(self)
            web.navigationDelegate = nil
            browser = nil
            sheet = nil
            return false
        }
        nav.presentationController?.delegate = self
        return true
    }

    private func watch<Source: NSObject>(_ source: Source, path: KeyPath<Source, URL?>) {
        locationChange = source.observe(path, options: [.new]) { [weak self, weak source] _, _ in
            Task { @MainActor in
                guard let self, self.completion != nil, let url = source?[keyPath: path] else { return }
                self.accept(url, main: true)
            }
        }
    }
    @objc func stop() { end(nil, ASWebAuthenticationSessionError(.canceledLogin)) }
    @objc func invalidPresenter() { end(nil, ASWebAuthenticationSessionError(.presentationContextInvalid)) }
    @objc func disconnected() {
        originScene = nil
        stop()
    }
    func refuse() { end(nil, ccWebRefused()) }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { stop() }
    private func end(_ url: URL?, _ error: Error?) {
        guard let done = completion else { return }
        completion = nil
        observerCenter.removeObserver(self)
        locationChange?.invalidate()
        locationChange = nil
        browser?.navigationDelegate = nil
        browser?.stopLoading()
        browser = nil
        sheet?.presentationController?.delegate = nil
        let nav = sheet
        sheet = nil
        let owner = Self.sessions.removeValue(forKey: ObjectIdentifier(self))
        // UIKit need not run a transition completion after scene removal.
        // Deliver independently and leave no retain path through the panel.
        if let nav, nav.presentingViewController != nil, !nav.isBeingDismissed {
            nav.dismiss(animated: originScene != nil)
        }
        #if targetEnvironment(simulator)
        CCWebTrial.current?.replies += 1
        #endif
        withExtendedLifetime(owner) { done(url as NSURL?, error as NSError?) }
    }

    func returning(_ url: URL, main: Bool) -> Bool {
        main && Self.transport(url) && ccWebMatches(callback, url as NSURL)
    }

    // A landing page may supply the result only after its first response.
    // Never manufacture a query or fragment. Return the original URL.
    func ready(_ url: URL, main: Bool) -> Bool {
        guard returning(url, main: main), let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return false }
        let fragment = parts.percentEncodedFragment.flatMap { URLComponents(string: "?" + $0) }
        let apple = fragment?.queryItems?.contains {
            ($0.name == "code" || $0.name == "error") && !($0.value ?? "").isEmpty
        } == true
        if fragmentRequired { return apple }
        // The window adapter also handles headerless browser handoffs.
        return (apple && !ccWebQueryConsumer(callback)) || (parts.queryItems?.contains { !$0.name.isEmpty && !($0.value ?? "").isEmpty } == true)
    }

    @discardableResult func accept(_ url: URL, main: Bool) -> Bool {
        guard ready(url, main: main) else { return false }
        end(url, nil)
        return true
    }

    func permitted(_ request: URLRequest) -> Bool {
        guard let url = request.url else { return false }
        if request.value(forHTTPHeaderField: "X-Claude-Apple-State") == nil { return true }
        return Self.transport(url) && url == location
    }

    func allowedTarget(_ request: URLRequest, present: Bool) -> Bool {
        if present && permitted(request) { return true }
        refuse()
        return false
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard webView === browser else { decisionHandler(.cancel); return }
        guard allowedTarget(navigationAction.request, present: navigationAction.targetFrame != nil),
              let frame = navigationAction.targetFrame, let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if ready(url, main: frame.isMainFrame) {
            decisionHandler(.cancel)
            end(url, nil)
            return
        }
        #if targetEnvironment(simulator)
        if localProbe {
            if url.absoluteString == "about:blank" { decisionHandler(.allow) }
            else { decisionHandler(.cancel); end(nil, CocoaError(.featureUnsupported)) }
            return
        }
        #endif
        if !frame.isMainFrame || Self.transport(url) {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
            refuse()
        }
    }
    // Some redirects reach response policy without a second action.
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard webView === browser else { decisionHandler(.cancel); return }
        response(navigationResponse.response.url, main: navigationResponse.isForMainFrame, decisionHandler)
    }
    func response(_ candidate: URL?, main: Bool, _ decisionHandler: (WKNavigationResponsePolicy) -> Void) {
        if let url = candidate, ready(url, main: main) {
            decisionHandler(.cancel)
            end(url, nil)
        } else { decisionHandler(.allow) }
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        sheet?.topViewController?.title = webView.url?.host
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === browser, let url = webView.url { accept(url, main: true) }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { end(nil, error) }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { end(nil, error) }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { end(nil, CocoaError(.featureUnsupported)) }
}
@MainActor private final class CCWebPanel: UINavigationController {
    var lost: (() -> Void)?
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.presentingViewController == nil else { return }
            self.lost?()
        }
    }
}
@_silgen_name("cc_web_query_consumer")
private func ccWebQueryConsumer(_ cb: AnyObject) -> Bool
@_silgen_name("cc_web_fragment_consumer")
private func ccWebFragmentConsumer(_ cb: AnyObject) -> Bool
@_silgen_name("cc_web_https_callback")
private func ccWebHTTPSCallback(_ cb: AnyObject) -> Bool
@_silgen_name("cc_web_same_origin")
private func ccWebSameOrigin(_ callback: AnyObject, _ location: NSURL) -> Bool
@_silgen_name("cc_web_matches")
private func ccWebMatches(_ callback: AnyObject, _ location: NSURL) -> Bool
