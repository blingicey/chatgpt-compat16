import AuthenticationServices
import UIKit

@_silgen_name("cc_authorization_registration")
func ccClaudeRegistrationEnabled() -> Int32

// All cases carry the original framework object. No part of the credential
// is read, copied into another representation, or retained by the bridge.
public enum CCASAuthorizationResult {
    case passkeyAssertion(ASAuthorizationPlatformPublicKeyCredentialAssertion)
    case passkeyRegistration(ASAuthorizationPlatformPublicKeyCredentialRegistration)
    case securityKeyAssertion(ASAuthorizationSecurityKeyPublicKeyCredentialAssertion)
    case securityKeyRegistration(ASAuthorizationSecurityKeyPublicKeyCredentialRegistration)
    case appleID(ASAuthorizationAppleIDCredential)
    case password(ASPasswordCredential)

    fileprivate init(system value: AnyObject) throws {
        switch value {
        case let v as ASAuthorizationPlatformPublicKeyCredentialAssertion: self = .passkeyAssertion(v)
        case let v as ASAuthorizationPlatformPublicKeyCredentialRegistration: self = .passkeyRegistration(v)
        case let v as ASAuthorizationSecurityKeyPublicKeyCredentialAssertion: self = .securityKeyAssertion(v)
        case let v as ASAuthorizationSecurityKeyPublicKeyCredentialRegistration: self = .securityKeyRegistration(v)
        case let v as ASAuthorizationAppleIDCredential: self = .appleID(v)
        case let v as ASPasswordCredential: self = .password(v)
        default: throw ASAuthorizationError(.invalidResponse)
        }
    }
}

@_silgen_name("cc_authorization_excluded")
private func ccCannotEnforceExclusions(_ request: ASAuthorizationRequest) -> Int32

@MainActor public struct CCAuthorizationController {
    nonisolated init() {}

    public func performRequests(_ requests: [ASAuthorizationRequest]) async throws -> CCASAuthorizationResult {
        try await submit(requests, options: nil)
    }

    public func performRequests(
        _ requests: [ASAuthorizationRequest], options: ASAuthorizationController.RequestOptions
    ) async throws -> CCASAuthorizationResult {
        try await submit(requests, options: options)
    }

    public func performRequest(_ request: ASAuthorizationRequest) async throws -> CCASAuthorizationResult {
        try await submit([request], options: nil)
    }

    public func performRequest(
        _ request: ASAuthorizationRequest, options: ASAuthorizationController.RequestOptions
    ) async throws -> CCASAuthorizationResult {
        try await submit([request], options: options)
    }

    private func submit(_ requests: [ASAuthorizationRequest],
                        options: ASAuthorizationController.RequestOptions?) async throws -> CCASAuthorizationResult {
        try Task.checkCancellation()
        guard !requests.isEmpty, !requests.contains(where: { ccCannotEnforceExclusions($0) != 0 }),
              let anchor = ccAuthAnchor() else {
            throw ASAuthorizationError(.notHandled)
        }
        let operation = CCSystemAuthorization(anchor)
        return try await operation.run(requests, options)
    }
}

// One operation per call. The suspended task keeps this delegate alive
// because ASAuthorizationController holds both of its delegates weakly.
@MainActor private final class CCSystemAuthorization: NSObject, ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding {
    private let window: UIWindow
    private var controller: ASAuthorizationController?
    private var requestedPRF = false
    private var reply: CheckedContinuation<CCASAuthorizationResult, Error>?

    init(_ window: UIWindow) {
        self.window = window
        super.init()
    }

    func run(_ requests: [ASAuthorizationRequest],
             _ options: ASAuthorizationController.RequestOptions?) async throws -> CCASAuthorizationResult {
        defer { withExtendedLifetime(self) {} }
        if requests.count == 1, let request = requests.first as? ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest {
            requestedPRF = CCRegistrationPRF.requested(request)
        }
        return try await withTaskCancellationHandler(operation: {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let c = ASAuthorizationController(authorizationRequests: requests)
                reply = continuation
                controller = c
                c.presentationContextProvider = self
                c.delegate = self
                #if targetEnvironment(simulator)
                if let double = CCAuthorizationDouble.current {
                    double.start(c, self, options)
                    return
                }
                #endif
                if let options {
                    c.performRequests(options: options)
                } else {
                    c.performRequests()
                }
            }
        }, onCancel: {
            Task { @MainActor in self.cancelRequest() }
        }, isolation: MainActor.shared)
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        window
    }

    func authorizationController(controller: ASAuthorizationController,
                                 didCompleteWithAuthorization authorization: ASAuthorization) {
        guard controller === self.controller else { return }
        complete(Result {
            let result = try CCASAuthorizationResult(system: authorization.credential as AnyObject)
            if requestedPRF, case let .passkeyRegistration(registration) = result {
                CCRegistrationPRF.mark(registration, true)
            }
            return result
        })
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        guard controller === self.controller else { return }
        // Includes the system's ASAuthorizationError.canceled on dismissal.
        complete(.failure(error))
    }

    private func cancelRequest() {
        complete(.failure(CancellationError()), cancel: true)
    }

    private func complete(_ result: Result<CCASAuthorizationResult, Error>, cancel: Bool = false) {
        guard let c = controller, let reply else { return }
        // Remove the reply and detach before cancel(), even if a controller
        // synchronously reenters its delegate during cancellation.
        self.reply = nil
        controller = nil
        c.delegate = nil
        c.presentationContextProvider = nil
        if cancel {
            #if targetEnvironment(simulator)
            if let double = CCAuthorizationDouble.current {
                double.cancel(c)
            } else {
                c.cancel()
            }
            #else
            c.cancel()
            #endif
        }
        reply.resume(with: result)
    }
}

#if targetEnvironment(simulator)
// This fixture substitutes the two calls that could present or dismiss
// system UI. Use request objects only. No successful authorization is
// synthesized and no account, credential or network service is accessed.
@MainActor private final class CCAuthorizationDouble {
    static var current: CCAuthorizationDouble?
    var cancelTask = false
    var started = 0
    var cancelled = 0
    var valid = false
    var detached = false
    var expectedCount = 1
    var expectedOptions: ASAuthorizationController.RequestOptions?
    weak var liveController: ASAuthorizationController?
    weak var liveOperation: CCSystemAuthorization?

    func start(_ c: ASAuthorizationController, _ op: CCSystemAuthorization,
               _ options: ASAuthorizationController.RequestOptions?) {
        started += 1
        liveController = c
        liveOperation = op
        valid = c.delegate === op && c.presentationContextProvider === op &&
                op.presentationAnchor(for: c) === ccAuthAnchor() &&
                c.authorizationRequests.count == expectedCount && options == expectedOptions
        if cancelTask {
            withUnsafeCurrentTask { $0?.cancel() }
        } else {
            op.authorizationController(controller: c, didCompleteWithError: ASAuthorizationError(.canceled))
            checkLateDelivery(c, op)
        }
    }

    func cancel(_ c: ASAuthorizationController) {
        cancelled += 1
        if let op = liveOperation { checkLateDelivery(c, op) }
    }

    private func checkLateDelivery(_ c: ASAuthorizationController, _ op: CCSystemAuthorization) {
        detached = c.delegate == nil && c.presentationContextProvider == nil
        op.authorizationController(controller: c, didCompleteWithError: ASAuthorizationError(.failed))
    }
}

@_silgen_name("cc_check_authorization_excluded")
private func ccCheckExclusionPolicy(_ request: ASAuthorizationRequest) -> Int32

@MainActor func ccTestClaudeAuthorization(_ log: CCRoundLog) async {
    let bridge = CCAuthorizationController()
    let one = ASAuthorizationPasswordProvider().createRequest()
    let two = ASAuthorizationAppleIDProvider().createRequest()
    let labels = ["single", "options", "multiple", "cancel", "precancel", "empty", "multiOptions"]
    for (index, name) in labels.enumerated() {
        let double = CCAuthorizationDouble()
        double.cancelTask = index == 3
        if index == 1 || index == 6 { double.expectedOptions = .preferImmediatelyAvailableCredentials }
        if index == 2 || index == 6 { double.expectedCount = 2 }
        CCAuthorizationDouble.current = double
        defer { CCAuthorizationDouble.current = nil }
        // Cancel a child, never the enclosing fixture.
        let outcome = await Task { @MainActor () -> Bool in
            if index == 4 { withUnsafeCurrentTask { $0?.cancel() } }
            do {
                switch index {
                case 1: _ = try await bridge.performRequest(one, options: .preferImmediatelyAvailableCredentials)
                case 2: _ = try await bridge.performRequests([one, two])
                case 5: _ = try await bridge.performRequests([])
                case 6: _ = try await bridge.performRequests([one, two], options: .preferImmediatelyAvailableCredentials)
                default: _ = try await bridge.performRequest(one)
                }
                return false
            } catch is CancellationError {
                return index == 3 || index == 4
            } catch let e as ASAuthorizationError {
                return index == 5 ? e.code == .notHandled : (index < 3 || index == 6) && e.code == .canceled
            } catch { return false }
        }.value
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { done.resume() }
        }
        let lifecycle = (index == 4 || index == 5) ? double.started == 0 :
            double.started == 1 && double.valid && double.detached
        let released = double.liveController == nil && double.liveOperation == nil
        let valid = outcome && lifecycle && released && double.cancelled == (index == 3 ? 1 : 0)
        log.check(valid, "authorization." + name, "correct error, once, released",
                  "error=\(outcome) lifecycle=\(lifecycle) released=\(released) cancel=\(double.cancelled)")
    }
    let refusal = CCAuthorizationDouble()
    CCAuthorizationDouble.current = refusal
    let native = ccCheckExclusionPolicy(one)
    var rejected = false
    do { _ = try await bridge.performRequest(one) }
    catch let e as ASAuthorizationError { rejected = e.code == .notHandled }
    catch {}
    CCAuthorizationDouble.current = nil
    log.check(native >= 0 && rejected && refusal.started == 0, "authorization.exclude",
              "reject unenforceable list before UI", "nativeSetter=\(native) refused=\(rejected)")
    var invalid = false
    do { _ = try CCASAuthorizationResult(system: NSObject()) }
    catch let e as ASAuthorizationError { invalid = e.code == .invalidResponse }
    catch {}
    log.check(invalid, "authorization.invalid", "invalid response", "rejected=\(invalid)")
    let local = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: "localhost")
    let request = local.createCredentialAssertionRequest(challenge: Data())
    request.g16_prf = .inputValues(.init(saltInput1: Data(), saltInput2: nil), perCredentialInputValues: nil)
    let hint = NSObject()
    let untouched = CCRegistrationPRF.unsupported(hint) == nil
    CCRegistrationPRF.mark(hint, true)
    let unsupported = CCRegistrationPRF.unsupported(hint)?.isSupported == false
    CCRegistrationPRF.mark(hint, false)
    let absent = request.g16_prf == nil && untouched && unsupported && CCRegistrationPRF.unsupported(hint) == nil
    log.check(absent, "authorization.prf", "no extension attached", "absent=\(absent)")
}
#endif
