// Adapted from px86-dev/Encore-Lite shims/mobile/URL.swift (lines 40–74) at af53e2a (GPL-3.0).
// Changes: only the six component getters, renamed, exported for the Claude MAIN table (genuine_MAIN.tsv),
// not the string initializers; the host keeps the system's own nil for an empty name.
//
// iOS 16 has URL.host/path/user/password/query/fragment(percentEncoded:). Encore-Lite documents that its
// implementation stops the process for a URL that lacks the requested part (path on every 16.x; host and the
// four other optional parts before 16.7). Not observed here: the claudegap child probe could not call the
// system getters at all. Newer systems answer nil, or "" for the path. Claude MAIN
// calls host(percentEncoded:) from 11 sites (for example +0xf7fac) and path(percentEncoded:) from 5
// (for example +0x85f1c). Its imports of all six are bound to these functions by tools/patch_bin.py. They ask
// CoreFoundation, as Foundation does: a relative path stays relative, a Punycode host stays Punycode.
import Foundation

@_silgen_name("_CFURLCopyUserName") private func ccCopyUser(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?
@_silgen_name("_CFURLCopyPassword") private func ccCopyPassword(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?
@_silgen_name("_CFURLCopyQueryString") private func ccCopyQuery(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?
@_silgen_name("_CFURLCopyFragment") private func ccCopyFragment(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?

extension URL {
    @_silgen_name("$s10Foundation3URLV4host14percentEncodedSSSgSb_tF")
    public func cc16Host(percentEncoded: Bool) -> String? {
        guard let host = CFURLCopyHostName(self as CFURL) as String?, !host.isEmpty else { return nil }
        // CoreFoundation returns the name decoded.
        return percentEncoded
            ? host.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed.union(CharacterSet(charactersIn: ":")))
            : host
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
        ccCopyQuery(self as CFURL, !percentEncoded)?.takeRetainedValue() as String?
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
