#if targetEnvironment(simulator) && arch(arm64)
import Foundation

@_silgen_name("cc_sediment_parser")
private func sedimentParser() -> UnsafeRawPointer?

// Only observe the synchronous call on this thread and this synthetic input.
// Never store an application URL, request, query or file identifier in the log.
final class CCSedimentProbe {
    private static let key = "org.compat16.test.sediment"
    private let input: URL
    private(set) var calls = 0
    private(set) var encodedNil = 0
    init(_ input: URL) { self.input = input }
    static func observe(_ url: URL, encoded: Bool, missing: Bool) {
        guard Thread.isMainThread, let probe = Thread.current.threadDictionary[key] as? CCSedimentProbe,
              url == probe.input else { return }
        probe.calls += 1
        if encoded && missing { probe.encodedNil += 1 }
    }
    func run(_ parser: UnsafeRawPointer) -> Bool {
        // The parser borrows a resilient URL in x0. It returns the optional
        // shared conversation ID in x0/x1 and query items in x2. Neither is
        // present for the synthetic file without a query.
        typealias Parse = @convention(thin) (UnsafePointer<URL>) -> (String?, [URLQueryItem]?)
        let parse = unsafeBitCast(parser, to: Parse.self)
        let local = Thread.current.threadDictionary
        local[Self.key] = self
        defer { local.removeObject(forKey: Self.key) }
        let result = withUnsafePointer(to: input) { parse($0) }
        return result.0 == nil && result.1 == nil
    }
}

@MainActor @_cdecl("cc_selftest_sediment")
public func ccSelftestSediment() {
    let log = CCRoundLog("sediment")
    defer { log.done() }
    guard ProcessInfo.processInfo.environment["CC_SIM_OFFLINE"] == "1",
          let parser = sedimentParser(),
          let loader = NSClassFromString("FileServiceTransport.SedimentProtocol") as? URLProtocol.Type,
          let url = URL(string: "sediment://file_00000000abcd"), url.query == nil else {
        log.check(false, "source", "342 offline loader and query-less fixture", "unavailable")
        return
    }
    log.check(true, "source", "known loader", "offline=true framework=342 query=false")
    let request = URLRequest(url: url)
    let accepted = loader.canInit(with: request)
    log.check(accepted, "accept", "SedimentProtocol accepts request", "accepted=\(accepted)")
    guard accepted, let input = request.url else { return }
    let probe = CCSedimentProbe(input)
    log.trace("loader.parse")
    let parsed = probe.run(parser)
    log.check(probe.calls == 1 && probe.encodedNil == 1, "query", "one encoded nil via compat",
              "calls=\(probe.calls) encodedNil=\(probe.encodedNil)")
    log.check(parsed, "return", "loader returned without shared link metadata", "empty=\(parsed)")
}
#endif
