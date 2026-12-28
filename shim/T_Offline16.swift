#if targetEnvironment(simulator)
import Foundation

@_silgen_name("cc_offline_denied")
private func deniedRequests() -> UInt32

@MainActor @_cdecl("cc_selftest_offline16")
public func ccSelftestOffline16() {
    let log = CCRoundLog("offline16", timeout: 20)
    let sockets = ProcessInfo.processInfo.environment["CC_FIXTURE_SOCKET_DENIED"]
    log.check(sockets == "1", "socket", "no TCP or UDP socket", "blocked=\(sockets == "1")")
    let start = deniedRequests()
    let custom = URLSessionConfiguration.ephemeral
    custom.protocolClasses = []
    let sessions = [URLSession.shared, URLSession(configuration: .default),
                    URLSession(configuration: .ephemeral), URLSession(configuration: custom)]
    Task { @MainActor in
        for (i, session) in sessions.enumerated() {
            for scheme in ["http", "https"] {
                let id = "session\(i).\(scheme)"
                // Loopback only, even if the refusal handler is absent.
                let target = URL(string: "\(scheme)://127.0.0.1:1/")!
                do {
                    _ = try await session.data(from: target)
                    log.check(false, id, "local refusal", "unexpected response")
                } catch {
                    let e = error as NSError
                    log.check(e.domain == NSURLErrorDomain && e.code == NSURLErrorNotConnectedToInternet,
                              id, "local refusal", "code=\(e.code)")
                }
            }
        }
        let count = deniedRequests() - start
        log.check(count == 8, "refusals", "all eight requests intercepted", "count=\(count)")
        log.done()
    }
}
#endif
