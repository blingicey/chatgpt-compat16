#if targetEnvironment(simulator)
import Foundation
import MachO

// Only the web probe's in-memory, reserved-domain fixtures. These are the
// synchronous, side-effect-free lookups from the two response consumers.
// Do not enter a login task, construct credentials or invoke a continuation.
@MainActor
func ccWebAppParserTrial(_ url: URL, apple: Bool, intermediate: URL, cleanup: URL,
                         ssoRefusal: Bool, fragmentCode: Bool) -> Bool {
    guard let mode = getenv("CC_CLAUDE_PROBE"), String(cString: mode) == "web",
          ccClaudeRegistrationEnabled() == 1, let header = _dyld_get_image_header(0) else { return false }
    for item in [intermediate, url, cleanup] {
        guard item.scheme == "https", item.host == "fixture.invalid",
              item.path == "/return" || item.path == "/return/",
              item.user == nil, item.password == nil, item.port == nil else { return false }
    }
    let image = UnsafeRawPointer(header)
    func check(_ site: Int, _ instruction: UInt32) -> Bool {
        image.load(fromByteOffset: site, as: UInt32.self) == instruction
    }
    // Pin callers and callees in addition to the shared image/layout check.
    guard check(0x2d97fc4, 0x97c8d3d9), check(0x2d97fe0, 0x97c8d3d2),
          check(0x2d97fe8, 0x9409c071), check(0x2cf12dc, 0x97cb71a9),
          check(0x2cf12e8, 0xb4000101), check(0x2cf12f4, 0x97cb71a3),
          check(0x2cf1300, 0xb50003e1), check(0x2cf1304, 0x976c0314),
          check(0x2cf1308, 0x5280d215), check(0x1fccf28, 0xa9bf7bfd),
          check(0x1fccf48, 0x97a08ca2), check(0x1fccfc8, 0x97a0b5a2),
          check(0x1fcd980, 0xa9bf7bfd), check(0x1fcd9dc, 0x97a0b5a2),
          check(0x30081ac, 0xa9bf7bfd), check(0x30081c8, 0x52800088) else { return false }

    // Both helpers borrow the name in x0/x1. The Apple helper borrows
    // URLComponents indirectly in x2. SSO borrows optional Array storage.
    typealias FragmentItem = @convention(thin) (String, URLComponents) -> String?
    typealias QueryItem = @convention(thin) (String, [URLQueryItem]?) -> String?
    let fragmentItem = unsafeBitCast(image.advanced(by: 0x1fccf28), to: FragmentItem.self)
    let queryItem = unsafeBitCast(image.advanced(by: 0x1fcd980), to: QueryItem.self)
    func fields(_ item: URL) -> (String?, String?) {
        if apple {
            // MAIN +2d97fac..fe0 assigns the encoded fragment to *query*.
            var parts = URLComponents()
            parts.query = item.fragment(percentEncoded: true)
            let code = fragmentItem("code", parts)
            return (code, code == nil ? fragmentItem("error", parts) : nil)
        }
        let items = URLComponents(url: item, resolvingAgainstBaseURL: false)?.queryItems
        return (queryItem("code", items), queryItem("state", items))
    }
    guard fields(intermediate) == (nil, nil) else { return false }
    let result = fields(url)
    guard fields(cleanup) == (nil, nil) else { return false }
    if apple && fragmentCode {
        // Only verify selection of the literal placeholder by the lookup.
        // No account, credential or successful provider result is built.
        guard result == ("fixture", nil) else { return false }
    } else if apple {
        guard result.0 == nil, let refusal = result.1, refusal == "fixture" else { return false }
        // The raw-value initializer consumes the string (+abfeb0..+abfecc).
        // An unrecognized refusal returns the optional enum's nil tag. MAIN
        // maps it to invalidResponse at +2d97ff4..ffc. No success is created.
        typealias Refusal = @convention(thin) (__owned String) -> UInt8
        let parse = unsafeBitCast(image.advanced(by: 0x30081ac), to: Refusal.self)
        guard parse(refusal) == 4, parse("invalid_response") == 2 else { return false }
    } else {
        // +2cf12e8 CBZ X1 goes to +2cf1308 for missing code. A missing
        // state falls through +2cf1300/304 to the same error path. A pair
        // with either an empty or a valueless error still supplies both.
        if ssoRefusal {
            guard result == (nil, nil) else { return false }
        } else {
            guard result == ("fixture", "fixture") else { return false }
        }
    }

    // Exercise the discrepancy that led to rejecting duplicates. Both
    // lookups stop at the first match, even if it is empty or has no value.
    for name in ["code", apple ? "error" : "state"] {
        for first: String? in [nil, ""] {
            var parts = URLComponents()
            parts.queryItems = [URLQueryItem(name: name, value: first),
                                URLQueryItem(name: name, value: "fixture")]
            let chosen = apple ? fragmentItem(name, parts) : queryItem(name, parts.queryItems)
            guard chosen == first else { return false }
        }
    }
    return true
}
#endif
