// Adapted from px86-dev/Encore-Lite tests/mobile/URLParts.swift at af53e2a (GPL-3.0).
// Changes: one getter per process so a trap in one Foundation getter cannot hide
// the others; synthetic example hosts; extra cases for a missing authority, an
// empty user, IPv6, escaped separators, Punycode, local file/data URLs and
// URLs relative to a base; a
// second mode that asks libGPTCompat16's replacement (C entry cc16_url_part)
// for every case in one process, since the replacement returns nil instead of
// trapping and loading the library takes seconds.
//
// Simulator probe only. No network: URLs are parsed locally and never opened.
// usage: url_parts count
//        url_parts system <case> <getter 0-5> <encoded 0|1>
//        url_parts compatall <libGPTCompat16 path>
// system prints "VALUE\t<text>", "NIL" or "NOURL"; a trapping getter ends the
// process. compatall prints "<case>\t<getter>\t<encoded>\t" before each answer.
import Darwin
import Foundation

let cases = [
    "https://accounts.example.com/o/oauth2/v2/auth?client_id=1&scope=a%20b",
    "com.example.apps.1-a:/oauth2redirect?code=4%2F0A&state=x",
    "https://us%40er:p%3Ass@example.com:8080/a%20b?q=%C3%A9#f%20g",
    "https://user@example.com",
    "https://example.com/?#",
    "mailto:someone@example.com",
    "file:///var/mobile/a%20b",
    "relative/path",
    "https://@example.com/",
    "http://[::1]:8080/a",
    "https://example.com/a%2Fb?x=%26#y%23",
    "https://xn--fsqu00a.xn--0zwm56d/",
    "file://localhost/tmp/x",
    "data:image/png;base64,AAAA",
    "https://example.com",
    "about:blank",
    "sub/page%20x?q=1#f | https://us:pw@example.com/dir/",
    "//other.example.org/p | https://example.com/",
]
let getters = ["user", "password", "host", "path", "query", "fragment"]

@available(iOS 16, *)
func system(_ url: URL, _ getter: Int, _ encoded: Bool) -> String? {
    switch getter {
    case 0: return url.user(percentEncoded: encoded)
    case 1: return url.password(percentEncoded: encoded)
    case 2: return url.host(percentEncoded: encoded)
    case 3: return url.path(percentEncoded: encoded)
    case 4: return url.query(percentEncoded: encoded)
    default: return url.fragment(percentEncoded: encoded)
    }
}

func emit(_ value: String?) {
    guard let value else { print("NIL"); return }
    // Show control characters and tabs visibly; the inputs above are ASCII.
    let shown = value.unicodeScalars.map { $0.value < 0x20 || $0 == "\\" ? String(format: "\\x%02x", $0.value) : String($0) }.joined()
    print("VALUE\t" + shown)
}

func parse(_ text: String) -> URL? {
    // "<relative> | <base>" builds a URL relative to a base, as an app resolves a link.
    let pieces = text.components(separatedBy: " | ")
    return pieces.count == 2 ? URL(string: pieces[0], relativeTo: URL(string: pieces[1])) : URL(string: pieces[0])
}

setbuf(stdout, nil)
let args = CommandLine.arguments
if args.count == 2 && args[1] == "count" {
    print(cases.count)
    exit(0)
}
if args.count == 3 && args[1] == "compatall" {
    typealias Entry = @convention(c) (UnsafePointer<CChar>, Int32, Bool, UnsafeMutablePointer<Bool>) -> UnsafeMutablePointer<CChar>?
    guard let lib = dlopen(args[2], RTLD_NOW | RTLD_FIRST), let sym = dlsym(lib, "cc16_url_part") else {
        fputs("compat entry missing: \(dlerror().map { String(cString: $0) } ?? "no dlerror")\n", stderr)
        exit(4)
    }
    let entry = unsafeBitCast(sym, to: Entry.self)
    for (index, text) in cases.enumerated() {
        for getter in getters.indices {
            for flag in [1, 0] {
                print("\(index)\t\(getter)\t\(flag)\t", terminator: "")
                guard parse(text) != nil else { print("NOURL"); continue }
                var present = false
                let out = text.withCString { entry($0, Int32(getter), flag == 1, &present) }
                if present, let out { emit(String(cString: out)) } else { emit(nil) }
                free(out)
            }
        }
    }
    exit(0)
}
guard args.count == 5 && args[1] == "system",
      let index = Int(args[2]), cases.indices.contains(index),
      let getter = Int(args[3]), getters.indices.contains(getter),
      let flag = Int(args[4]), flag == 0 || flag == 1 else {
    fputs("usage error\n", stderr)
    exit(2)
}
guard #available(iOS 16, *) else { exit(3) }
guard let url = parse(cases[index]) else { print("NOURL"); exit(0) }
emit(system(url, getter, flag == 1))
exit(0)
