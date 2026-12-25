#if targetEnvironment(simulator)
import Foundation

// Only parse local strings. Check the encoded form so a separator or a
// pre-existing escape that gets encoded a second time cannot go unnoticed.
@MainActor @_cdecl("cc_selftest_links")
public func cc_selftest_links() {
    let log = CCRoundLog("links")
    @MainActor func check(_ label: String, _ input: String, _ expected: String?, encode: Bool) {
        let link = URL(string: input, encodingInvalidCharacters: encode)?.absoluteString
        let parts = URLComponents(string: input, encodingInvalidCharacters: encode)?.string
        log.check(link == expected, "\(label)URL", expected ?? "nil", link ?? "nil")
        log.check(parts == expected, "\(label)Parts", expected ?? "nil", parts ?? "nil")
    }
    let raw = "https://example.invalid/a%2Fb/50% off?tax=9%&v=%23#notes"
    let escaped = "https://example.invalid/a%2Fb/50%25%20off?tax=9%25&v=%23#notes"
    check("mixed", raw, escaped, encode: true)
    check("strict", raw, nil, encode: false)
    check("valid", escaped, escaped, encode: false)
    check("unchanged", escaped, escaped, encode: true)
    check("relative", "../part 1/100%", "../part%201/100%25", encode: true)
    check("partial", "report%7?filter=%XZ#50%", "report%257?filter=%25XZ#50%25", encode: true)
    check("adjacent", "a%%20b", "a%25%20b", encode: true)
    check("space", "chat path", "chat%20path", encode: true)
    check("spaceStrict", "chat path", nil, encode: false)
    check("escapedSpace", "/a%2Fb c", "/a%2Fb%20c", encode: true)
    check("escapedSpaceStrict", "/a%2Fb c", nil, encode: false)
    check("emptyParts", "?", "?", encode: false)
    log.done()
}
#endif
