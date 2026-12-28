// Adapted from px86-dev/Encore-Lite shims/mobile/URL.swift at af53e2a (GPL-3.0).
// Changes: only the six getters, not the string initializers. All six take
// the original URL, including its base, and preserve an empty path or nil
// optional component. A simulator-only adapter supports offline comparison.
//
// Claude MAIN uses these imports in many places (including host at +0xf7fac
// and path at +0x85f1c). See gpt/claude_url_j.md for the freestanding native
// comparison. Never implement these exports by calling the same URL methods
// from inside this library, where they would refer back to these definitions.
import Foundation

@_silgen_name("_CFURLCopyUserName") private func ccCopyUser(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?
@_silgen_name("_CFURLCopyPassword") private func ccCopyPassword(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?
@_silgen_name("_CFURLCopyQueryString") private func ccCopyQuery(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?
@_silgen_name("_CFURLCopyFragment") private func ccCopyFragment(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?

extension URL {
    @_silgen_name("$s10Foundation3URLV4host14percentEncodedSSSgSb_tF")
    public func cc16Host(percentEncoded: Bool) -> String? {
        guard let host = CFURLCopyHostName(self as CFURL) as String?, !host.isEmpty else { return nil }
        guard percentEncoded else { return host }
        // Re-encoding would drop escapes of unreserved characters. Read the
        // original host slice (including one inherited from a base), only
        // accepting it when it decodes to the same host. Foundation's host
        // omits IPv6 brackets even when the URLComponents range includes them.
        if let parts = URLComponents(url: self, resolvingAgainstBaseURL: true),
           let text = parts.string, let range = parts.rangeOfHost {
            let raw = String(text[range])
            let name = raw.first == "[" && raw.last == "]" ? String(raw.dropFirst().dropLast()) : raw
            if name.removingPercentEncoding == host { return name }
        }
        return host.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed.union(CharacterSet(charactersIn: ":")))
    }
    @_silgen_name("$s10Foundation3URLV4path14percentEncodedSSSb_tF")
    public func cc16Path(percentEncoded: Bool) -> String {
        guard let path = CFURLCopyPath(self as CFURL) as String? else { return "" }
        return percentEncoded ? path : path.removingPercentEncoding ?? path
    }
    @_silgen_name("$s10Foundation3URLV4user14percentEncodedSSSgSb_tF")
    public func cc16User(percentEncoded: Bool) -> String? {
        ccCopyUser(self as CFURL, !percentEncoded)?.takeRetainedValue() as String?
    }
    @_silgen_name("$s10Foundation3URLV8password14percentEncodedSSSgSb_tF")
    public func cc16Password(percentEncoded: Bool) -> String? {
        ccCopyPassword(self as CFURL, !percentEncoded)?.takeRetainedValue() as String?
    }
    @_silgen_name("$s10Foundation3URLV5query14percentEncodedSSSgSb_tF")
    public func cc16Query(percentEncoded: Bool) -> String? {
        let result = ccCopyQuery(self as CFURL, !percentEncoded)?.takeRetainedValue() as String?
        #if targetEnvironment(simulator) && arch(arm64)
        CCSedimentProbe.observe(self, encoded: percentEncoded, missing: result == nil)
        #endif
        return result
    }
    @_silgen_name("$s10Foundation3URLV8fragment14percentEncodedSSSgSb_tF")
    public func cc16Fragment(percentEncoded: Bool) -> String? {
        ccCopyFragment(self as CFURL, !percentEncoded)?.takeRetainedValue() as String?
    }
}

// Standalone simulator comparison against a fresh Foundation process.
// This C adapter shares the sample convention of the two ChatGPT profiles.
#if targetEnvironment(simulator)
@_cdecl("cc16_url_part")
public func cc16URLPart(_ text: UnsafePointer<CChar>, _ getter: Int32, _ encoded: Bool,
                        _ present: UnsafeMutablePointer<Bool>) -> UnsafeMutablePointer<CChar>? {
    let pair = String(cString: text).components(separatedBy: " | ")
    let base = pair.count == 2 ? URL(string: pair[1]) : nil
    present.pointee = false
    guard (pair.count == 1 || base != nil), let url = URL(string: pair[0], relativeTo: base) else { return nil }
    let result: String?
    switch getter {
    case 0: result = url.cc16User(percentEncoded: encoded)
    case 1: result = url.cc16Password(percentEncoded: encoded)
    case 2: result = url.cc16Host(percentEncoded: encoded)
    case 3: result = url.cc16Path(percentEncoded: encoded)
    case 4: result = url.cc16Query(percentEncoded: encoded)
    case 5: result = url.cc16Fragment(percentEncoded: encoded)
    default: return nil
    }
    guard let result else { return nil }
    present.pointee = true
    return strdup(result)
}
#endif
