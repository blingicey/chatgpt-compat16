// Adapted from px86-dev/Encore-Lite shims/mobile/URL.swift at af53e2a (GPL-3.0).
// Changes: only the six percentEncoded getters (the string constructors stay in
// Misc.swift); host and path read the same CoreFoundation answers but keep an
// empty path for a URL without one; names of the Swift entry points follow this
// project (cc16...); a simulator-only C entry for tools/url_parts.sh.
//
// iOS 16 Foundation has these getters, but its implementation force-unwraps the
// CoreFoundation answer, so asking a URL for a part it does not have ends the
// process (tools/url_parts.sh measures which getter traps on which runtime;
// Encore-Lite reports host and path up to 16.6 and user/password/query/fragment
// on 16.0). Newer systems answer nil, or "" for the path. The patch tables send
// the app's imports here; nothing in this library calls the system getters.
import CoreFoundation
import Foundation

// What Foundation itself asks: the part as written, or with percent escapes removed.
@_silgen_name("_CFURLCopyUserName") private func ccCopyUser(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?
@_silgen_name("_CFURLCopyPassword") private func ccCopyPassword(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?
@_silgen_name("_CFURLCopyQueryString") private func ccCopyQuery(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?
@_silgen_name("_CFURLCopyFragment") private func ccCopyFragment(_ url: CFURL, _ decoded: Bool) -> Unmanaged<CFString>?

extension URL {
    @_silgen_name("$s10Foundation3URLV4host14percentEncodedSSSgSb_tF")
    public func cc16Host(percentEncoded: Bool) -> String? {
        // CFURLCopyHostName answers decoded, for the resolved URL.
        guard let host = CFURLCopyHostName(absoluteURL as CFURL) as String?, !host.isEmpty else { return nil }
        guard percentEncoded else { return host }
        return host.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed.union(CharacterSet(charactersIn: ":"))) ?? host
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

#if targetEnvironment(simulator)
// tools/url_parts.swift compat mode. "<relative> | <base>" builds a relative URL.
@_cdecl("cc16_url_part")
public func cc16URLPart(_ text: UnsafePointer<CChar>, _ getter: Int32, _ encoded: Bool,
                        _ present: UnsafeMutablePointer<Bool>) -> UnsafeMutablePointer<CChar>? {
    present.pointee = false
    let parts = String(cString: text).components(separatedBy: " | ")
    let url = parts.count == 2 ? URL(string: parts[0], relativeTo: URL(string: parts[1])) : URL(string: parts[0])
    guard let url else { return nil }
    let value: String?
    switch getter {
    case 0: value = url.cc16User(percentEncoded: encoded)
    case 1: value = url.cc16Password(percentEncoded: encoded)
    case 2: value = url.cc16Host(percentEncoded: encoded)
    case 3: value = url.cc16Path(percentEncoded: encoded)
    case 4: value = url.cc16Query(percentEncoded: encoded)
    default: value = url.cc16Fragment(percentEncoded: encoded)
    }
    guard let value else { return nil }
    present.pointee = true
    return strdup(value)
}
#endif
