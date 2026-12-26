import Foundation
import CryptoKit
import Network
import WebKit
import AuthenticationServices

// All values crossing these Swift boundaries use the resilient calling
// convention. The app imports the enum tags, metadata and four witness
// tables even on paths where the eventual operation throws. Only our
// unsupported initializers consume these local, empty marker protocols.
public protocol CCHPKEDiffieHellmanPublicKey {}
public protocol CCHPKEDiffieHellmanPrivateKey {}
extension Curve25519.KeyAgreement.PublicKey: CCHPKEDiffieHellmanPublicKey {}
extension Curve25519.KeyAgreement.PrivateKey: CCHPKEDiffieHellmanPrivateKey {}
extension P256.KeyAgreement.PublicKey: CCHPKEDiffieHellmanPublicKey {}
extension P521.KeyAgreement.PublicKey: CCHPKEDiffieHellmanPublicKey {}

// No algorithms, fallback mechanism or key generation. Fail on both
// throwing initializers before the caller can use a sender or recipient.
public enum CCHPKE {
    public enum KDF { case HKDF_SHA256 }
    public enum KEM { case P256_HKDF_SHA256, Curve25519_HKDF_SHA256 }
    public enum AEAD { case AES_GCM_128, AES_GCM_256 }
    public struct Ciphersuite {
        public init(kem: KEM, kdf: KDF, aead: AEAD) {}
        private init() {}
        public static var P521_SHA512_AES_GCM_256: Self { Self() }
    }
    public struct Sender {
        public init<Key: CCHPKEDiffieHellmanPublicKey>(recipientKey: Key,
                ciphersuite: Ciphersuite, info: Data) throws {
            throw CocoaError(.featureUnsupported)
        }
        public var encapsulatedKey: Data { Data() }
        public mutating func seal<D: DataProtocol>(_ value: D) throws -> Data {
            throw CocoaError(.featureUnsupported)
        }
    }
    public struct Recipient {
        public init<Key: CCHPKEDiffieHellmanPrivateKey>(privateKey: Key,
                ciphersuite: Ciphersuite, info: Data, encapsulatedKey: Data) throws {
            throw CocoaError(.featureUnsupported)
        }
        public mutating func open<D: DataProtocol>(_ value: D) throws -> Data {
            throw CocoaError(.featureUnsupported)
        }
    }
}

// G_Passkey.swift supplies the input types. The optional extension is
// absent on 16. No constructor for an assertion output is exposed.
extension CCPRFAssertionInput {
    public static func inputValues(_ values: InputValues,
            perCredentialInputValues: [Data: InputValues]?) -> Self { Self() }
}
public struct CCPRFAssertionOutput {
    public let first: SymmetricKey
    private init(first: SymmetricKey) { self.first = first }
}
extension ASAuthorizationPlatformPublicKeyCredentialAssertionRequest {
    public var g16_prf: CCPRFAssertionInput? {
        get { nil }
        set {}
    }
}
extension ASAuthorizationPlatformPublicKeyCredentialAssertion {
    public var g16_prf: CCPRFAssertionOutput? { nil }
}

// The app expects an empty native Swift Set when no companion is
// available. Its only direct call reads the count before enumerating.
@_silgen_name("$sSo22LADomainStateCompanionC19LocalAuthenticationE09availableC5TypesShySo15LACompanionTypeVGvg")
public func ccEmptyCompanionTypes() -> Set<Int> { [] }

extension CCWebAuthenticationSession {
    // The callback type is unavailable on iOS 16. Preserve the object
    // argument and let Swift emit the corresponding async Tu record.
    @_silgen_name("$s31_AuthenticationServices_SwiftUI03WebA7SessionV12authenticate5using8callback016preferredBrowserF022additionalHeaderFields10Foundation3URLVAK_So05ASWebaF8CallbackCAC0kF0VSgSDyS2SGtYaKF")
    public func ccUnsupportedSession(using url: URL, callback: AnyObject,
            preferredBrowserSession: BrowserSession?, additionalHeaderFields: [String: String]) async throws -> URL {
        throw CocoaError(.featureUnsupported)
    }
}

// WidgetHelper has no extension installed. Keep the associated types and
// method descriptors for the app's resilient conformance. A local wrapper
// can return its original object to the caller without creating a session.
public struct CCXPCRichError: Error {}
public protocol CCXPCPeerHandler {
    associatedtype Input
    associatedtype Output
    func handleIncomingRequest(_ request: Input) -> Output?
    func handleCancellation(error: CCXPCRichError)
}
public struct CCXPCDictionary {
    private let storage: AnyObject
    @_silgen_name("$s3XPC13XPCDictionaryVyACSo13OS_xpc_object_pcfC")
    public static func wrap(_ storage: AnyObject) -> Self { Self(storage: storage) }
    @_silgen_name("$s3XPC13XPCDictionaryV30withUnsafeUnderlyingDictionaryyxxSo13OS_xpc_object_pKXEKlF")
    public func withUnsafeUnderlyingDictionary<T>(_ body: (AnyObject) throws -> T) rethrows -> T {
        try body(storage)
    }
}
public final class CCXPCSession {
    @_silgen_name("$s3XPC10XPCSessionC14setTargetQueueyySo17OS_dispatch_queueCFTj")
    public func setTargetQueue(_ queue: DispatchQueue) {}
    @_silgen_name("$s3XPC10XPCSessionC22setCancellationHandleryyyAA12XPCRichErrorVcFTj")
    public func setCancellationHandler(_ handler: @escaping (CCXPCRichError) -> Void) {}
    @_silgen_name("$s3XPC10XPCSessionC25setIncomingMessageHandleryyAA13XPCDictionaryVSgAFcFTj")
    public func setIncomingMessageHandler(_ handler: @escaping (CCXPCDictionary) -> CCXPCDictionary?) {}
    @_silgen_name("$s3XPC10XPCSessionC4send7messageyAA13XPCDictionaryV_tKFTj")
    public func send(message: CCXPCDictionary) throws { throw CocoaError(.featureUnsupported) }
    @_silgen_name("$s3XPC10XPCSessionC6cancel6reasonySS_tFTj")
    public func cancel(reason: String) {}
    @_silgen_name("$s3XPC10XPCSessionC8activateyyKFTj")
    public func activate() throws { throw CocoaError(.featureUnsupported) }
}

public struct CCProxyConfiguration {
    public init(socksv5Proxy: NWEndpoint) {}
    public var allowFailover = false
}
@_silgen_name("cc_restrict_web_store")
private func ccRestrictWebStore(_ store: WKWebsiteDataStore)
extension WKWebsiteDataStore {
    public var g16_proxyConfigurations: [CCProxyConfiguration] {
        get { [] }
        set {
            if newValue.contains(where: { !$0.allowFailover }) { ccRestrictWebStore(self) }
        }
    }
}

#if targetEnvironment(simulator)
@_silgen_name("cc_check_settings_reply")
private func ccCheckSettingsReply(_ done: @escaping @convention(block) (Int32) -> Void)
@_silgen_name("cc_check_restricted_store")
private func ccCheckRestrictedStore(_ store: WKWebsiteDataStore, _ other: WKWebsiteDataStore) -> Int32
@MainActor func ccTestClaudeServices(_ log: CCRoundLog) async {
    log.check(ccEmptyCompanionTypes().isEmpty, "services.companions", "empty", "count=\(ccEmptyCompanionTypes().count)")
    let replies = await withCheckedContinuation { continuation in
        ccCheckSettingsReply { count in continuation.resume(returning: count) }
    }
    log.check(replies == 1, "services.settings", "one unsupported result", "count=\(replies)")
    let session = CCXPCSession()
    let value = NSObject()
    let dict = CCXPCDictionary.wrap(value)
    var called = false
    session.setTargetQueue(.main)
    session.setIncomingMessageHandler { _ in called = true; return nil }
    session.setCancellationHandler { _ in called = true }
    var rejected = 0
    do { try session.activate() } catch {
        if (error as? CocoaError)?.code == .featureUnsupported { rejected += 1 }
    }
    do { try session.send(message: dict) } catch {
        if (error as? CocoaError)?.code == .featureUnsupported { rejected += 1 }
    }
    session.cancel(reason: "")
    let same = dict.withUnsafeUnderlyingDictionary { $0 === value }
    log.check(!called && same && rejected == 2, "services.xpc", "unavailable", "same=\(same) rejected=\(rejected)")
    let store = WKWebsiteDataStore.nonPersistent()
    let other = WKWebsiteDataStore.nonPersistent()
    var proxy = CCProxyConfiguration(socksv5Proxy: .hostPort(host: "localhost", port: 1))
    proxy.allowFailover = false
    store.g16_proxyConfigurations = [proxy]
    let result = ccCheckRestrictedStore(store, other)
    log.check(result == 1, "services.webstore", "restricted only on marked store", "readback=\(result)")
}
#endif
