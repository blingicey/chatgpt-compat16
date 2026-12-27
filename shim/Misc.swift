// Small framework back-fills.
import Foundation

// MARK: - WidgetKit.ControlCenter (iOS 18)  (aliased: WidgetKit.ControlCenter -> GPTCompat16.CCControlCenter)
// iOS 16 has no Control Center widgets: reloads are no-ops.
public class CCControlCenter {
    public static let shared = CCControlCenter()
    init() {}
    public func reloadAllControls() {}
    public func currentControls() async throws -> [CCControlInfo] { [] }
    public func reloadControls(ofKind kind: String) {}
}

// MARK: - FinanceKit (iOS 17.4)  (aliased: FinanceKit.FinanceStore -> CCFinanceStore,
//                                          FinanceKit.AuthorizationStatus -> CCFinanceAuthorizationStatus)
// iOS 16: financial data is never available.
public enum CCFinanceAuthorizationStatus: Equatable, Sendable {
    case authorized, denied, notDetermined
}

public final class CCFinanceStore: @unchecked Sendable {
    public enum DataType: Sendable { case financialData }
    public static let shared = CCFinanceStore()
    init() {}
    public static func isDataAvailable(_ type: DataType) -> Bool { false }
    public func authorizationStatus() async throws -> CCFinanceAuthorizationStatus { .denied }
    public func requestAuthorization() async throws -> CCFinanceAuthorizationStatus { .denied }
}

// MARK: - MarketplaceKit (iOS 17.4)  (aliased: MarketplaceKit.AppDistributor -> CCAppDistributor)
public enum CCAppDistributor: Sendable {
    case appStore
    case testFlight
    case marketplace(String)
    case web
    case other
    public static var current: CCAppDistributor { get async throws { .appStore } }
}

// MARK: - Foundation (iOS 17 / 18)

extension URL {
    public init?(string: __shared String, encodingInvalidCharacters: Bool) {
        if let u = URL(string: string) { self = u; return }
        guard encodingInvalidCharacters else { return nil }
        // Preserve valid escapes (including encoded separators) alongside
        // literal percent signs in pasted text. The old parser rejects the
        // latter even after spaces and non-ASCII characters are escaped.
        let repaired = string.replacingOccurrences(of: "%(?![0-9a-fA-F]{2})", with: "%25", options: .regularExpression)
        let allowed = CharacterSet.urlFragmentAllowed.union(.urlPathAllowed)
            .union(.urlQueryAllowed).union(CharacterSet(charactersIn: "#%"))
        guard let encoded = repaired.addingPercentEncoding(withAllowedCharacters: allowed),
              let url = URL(string: encoded) else { return nil }
        self = url
    }
}

extension URLComponents {
    public init?(string: __shared String, encodingInvalidCharacters: Bool) {
        // iOS 16 can accept a bare percent or space by re-escaping the
        // entire component, including existing %HH separators. Keep native
        // parsing for unchanged escapes and for inputs such as the empty string.
        if !encodingInvalidCharacters && string.rangeOfCharacter(from: .whitespacesAndNewlines) != nil { return nil }
        let hasPercent = string.contains("%")
        if !hasPercent || string.range(of: "%(?![0-9a-fA-F]{2})", options: .regularExpression) == nil,
           let c = URLComponents(string: string), !hasPercent || c.string == string {
            self = c
            return
        }
        guard encodingInvalidCharacters, let u = URL(string: string, encodingInvalidCharacters: true),
              let c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return nil }
        self = c
    }
}

extension String {
    public func data(using encoding: String.Encoding, allowLossyConversion: Bool) -> Data? {
        (self as NSString).data(using: encoding.rawValue, allowLossyConversion: allowLossyConversion)
    }
}

// sim diagnostic helper for CompatObjC.m: reinterpret two registers returned by a Swift function as Data?
@_cdecl("cc_swift_data_to_nsdata")
public func ccSwiftDataToNSData(_ a: UInt, _ b: UInt) -> NSData? {
    let d = unsafeBitCast((a, b), to: Optional<Data>.self)
    return d.map { $0 as NSData }
}
