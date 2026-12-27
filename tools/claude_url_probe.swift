// A freestanding, simulator-only Foundation client. No application, network or
// sign-in. The native path uses the compiler's URL method calls, never a
// function pointer or a child of a process which has loaded the shim.
#if targetEnvironment(simulator)
import Foundation
import Darwin

let base = " | https://a:b@base.invalid/one/two?q#f"
let samples = [
    "https://a:b@full.invalid/d?q#f",
    "mailto:fixture",
    "https://bare.invalid",
    "https://xn--bcher-kva.invalid/d",
    "https://[fe80::1%25en0]/d",
    "https://%65xample.invalid/d",
    "https://b%C3%BCcher.invalid/d",
    "sub/d%20e?r#g" + base,
    "//other.invalid/d" + base,
    "?r" + base,
    "file:///tmp/d%20e",
    "file://localhost/tmp/d%20e"
]

// Report indices only. Unknown values are failures even if both calls return
// the same unknown value. The host alternatives distinguish normalization,
// retention of escapes, zone brackets and percent signs. Compare UTF-8 bytes.
let vocabulary = [
    "a", "b", "full.invalid", "/d", "q", "f", "bare.invalid",
    "xn--bcher-kva.invalid", "bücher.invalid", "b%C3%BCcher.invalid",
    "fe80::1%25en0", "fe80::1%en0", "[fe80::1%25en0]", "[fe80::1%en0]",
    "%65xample.invalid", "example.invalid", "base.invalid",
    "sub/d%20e", "sub/d e", "/one/sub/d%20e", "/one/sub/d e", "r", "g",
    "other.invalid", "/one/two", "/tmp/d%20e", "/tmp/d e", "localhost",
    "fixture", "b%c3%bccher.invalid", "fe80::1"
]

func classify(_ value: String?) -> String {
    guard let value else { return "nil" }
    if value.isEmpty { return "empty" }
    guard let i = vocabulary.firstIndex(where: { $0.utf8.elementsEqual(value.utf8) }) else { return "unknown" }
    return "v\(i)"
}

@inline(never)
func native(_ url: URL, _ selector: Int, _ encoded: Bool) -> String? {
    switch selector {
    case 0: return url.user(percentEncoded: encoded)
    case 1: return url.password(percentEncoded: encoded)
    case 2: return url.host(percentEncoded: encoded)
    case 3: return url.path(percentEncoded: encoded)
    case 4: return url.query(percentEncoded: encoded)
    default: return url.fragment(percentEncoded: encoded)
    }
}

let args = CommandLine.arguments
guard let process = dlopen(nil, RTLD_NOW), dlsym(process, "cc16_url_part") == nil else { exit(2) }
if args.count == 3 && args[1] == "compat" {
    typealias Lookup = @convention(c) (UnsafePointer<CChar>, Int32, Bool, UnsafeMutablePointer<Bool>) -> UnsafeMutablePointer<CChar>?
    guard let lib = dlopen(args[2], RTLD_NOW | RTLD_FIRST),
          let address = dlsym(lib, "cc16_url_part") else { exit(3) }
    let lookup = unsafeBitCast(address, to: Lookup.self)
    for (i, sample) in samples.enumerated() {
        for field in 0..<6 {
            for flag in [1, 0] {
                var present = false
                let result = sample.withCString { lookup($0, Int32(field), flag == 1, &present) }
                let value = result.map { String(cString: $0) }
                free(result)
                guard present == (value != nil) else { exit(4) }
                print("\(i) \(field) \(flag) \(classify(value))")
            }
        }
    }
    exit(0)
}
guard args.count == 4, let i = Int(args[1]), samples.indices.contains(i),
      let field = Int(args[2]), (0..<6).contains(field), ["0", "1"].contains(args[3]) else { exit(5) }
let pair = samples[i].components(separatedBy: " | ")
let root = pair.count == 2 ? URL(string: pair[1]) : nil
guard (pair.count == 1 || root != nil), let url = URL(string: pair[0], relativeTo: root) else { exit(6) }
// Only count a signal after parsing, not a launch or a URL initializer failure.
print("ready")
fflush(stdout)
print(classify(native(url, field, args[3] == "1")))
#endif
