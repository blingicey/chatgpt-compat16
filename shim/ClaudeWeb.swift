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
        guard let window = ccAuthAnchor() else {
            throw ASWebAuthenticationSessionError(.presentationContextNotProvided)
        }
        let call = CCWebCall(window)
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
                    continuation.resume(throwing: CocoaError(.featureUnsupported))
                    return
                }
                current = session
                result = continuation
                session.presentationContextProvider = self
                session.prefersEphemeralWebBrowserSession = ephemeral
                guard sendHeaders(session, headers as NSDictionary) else {
                    finish(.failure(CocoaError(.featureUnsupported)))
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
    // Match the system's self-retention after a successful start. Neither
    // UIKit's delegate slots nor a bar button's target retain their owner.
    @objc var activeSession: ASWebAuthenticationSession?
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
        guard Self.transport(location), let host = location.host?.lowercased() else { return nil }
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
        guard !started, let request = initialRequest(), var parent = window.rootViewController else { return false }
        while let other = parent.presentedViewController { parent = other }
        guard parent.viewIfLoaded?.window === window, !parent.isBeingDismissed else { return false }
        started = true
        initialHeaders.removeAll()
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
        let nav = UINavigationController(rootViewController: content)
        browser = web
        sheet = nav
        parent.present(nav, animated: true) { [weak self, weak web] in
            guard let web, self?.browser === web else { return }
            #if targetEnvironment(simulator)
            if self?.localProbe == true {
                // In-memory top-level redirect. Refuse all traffic before
                // asking WebKit to retrieve any resource.
                web.loadHTMLString("<meta http-equiv='refresh' content='0;url=https://fixture.invalid/return'>", baseURL: nil)
                return
            }
            #endif
            if web.load(request) == nil { self?.end(nil, CocoaError(.featureUnsupported)) }
        }
        guard nav.presentingViewController != nil else {
            web.navigationDelegate = nil
            browser = nil
            sheet = nil
            return false
        }
        nav.presentationController?.delegate = self
        return true
    }

    @objc func stop() { end(nil, ASWebAuthenticationSessionError(.canceledLogin)) }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { stop() }
    private func end(_ url: URL?, _ error: Error?) {
        guard let done = completion else { return }
        completion = nil
        browser?.navigationDelegate = nil
        browser?.stopLoading()
        browser = nil
        sheet?.presentationController?.delegate = nil
        let nav = sheet
        sheet = nil
        let owner = activeSession
        activeSession = nil
        let deliver = {
            withExtendedLifetime(owner) { done(url as NSURL?, error as NSError?) }
        }
        if let nav, nav.presentingViewController != nil, !nav.isBeingDismissed {
            nav.dismiss(animated: true, completion: deliver)
        } else { deliver() }
    }

    func returning(_ url: URL, main: Bool) -> Bool {
        main && Self.transport(url) && ccWebMatches(callback, url as NSURL)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard webView === browser else { decisionHandler(.cancel); return }
        guard let frame = navigationAction.targetFrame, let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            end(nil, CocoaError(.featureUnsupported))
            return
        }
        if returning(url, main: frame.isMainFrame) {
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
        if navigationAction.request.value(forHTTPHeaderField: "X-Claude-Apple-State") != nil &&
           (url.host?.lowercased() != location.host?.lowercased() || !Self.transport(url)) {
            decisionHandler(.cancel)
            end(nil, CocoaError(.featureUnsupported))
        } else if !frame.isMainFrame || Self.transport(url) {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
            end(nil, CocoaError(.featureUnsupported))
        }
    }
    // Some redirects reach response policy without a second action.
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard webView === browser else { decisionHandler(.cancel); return }
        if let url = navigationResponse.response.url, returning(url, main: navigationResponse.isForMainFrame) {
            decisionHandler(.cancel)
            end(url, nil)
        } else { decisionHandler(.allow) }
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        sheet?.topViewController?.title = webView.url?.host
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { end(nil, error) }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { end(nil, error) }
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { end(nil, CocoaError(.featureUnsupported)) }
}
@_silgen_name("cc_web_same_origin")
private func ccWebSameOrigin(_ callback: AnyObject, _ location: NSURL) -> Bool
@_silgen_name("cc_web_matches")
private func ccWebMatches(_ callback: AnyObject, _ location: NSURL) -> Bool
