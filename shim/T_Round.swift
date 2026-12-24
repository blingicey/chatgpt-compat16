#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Main-thread report sink. Persist every line in case the next operation aborts.
@MainActor
final class CCRoundLog {
    let name: String
    private let file: URL
    private var text = ""
    private var passed = 0
    private var failed = 0
    private var finished = false
    private var window: UIWindow?

    init(_ name: String) {
        self.name = name
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cc_out")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("selftest_\(name).txt")
        DispatchQueue.main.asyncAfter(deadline: .now() + 7.7) { [self] in
            guard !finished else { return }
            check(false, "deadline", "finished before 8 s", "timed out")
            done()
        }
    }
    private func emit(_ line: String) {
        let record = "[GPTCompat16][selftest:\(name)] \(line)\n"
        fputs(record, stderr)
        text += record
        do { try text.write(to: file, atomically: true, encoding: .utf8) }
        catch { fputs("[GPTCompat16][selftest:\(name)] log write failed\n", stderr) }
    }
    func check(_ ok: Bool, _ id: String, _ expected: String, _ detail: String) {
        guard !finished else { return }
        if ok { passed += 1; emit("PASS \(id) \(detail)") }
        else { failed += 1; emit("FAIL \(id) expected=\(expected) got=\(detail)") }
    }
    func done() {
        guard !finished else { return }
        finished = true
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
        emit("DONE \(name) pass=\(passed) fail=\(failed)")
    }
    func host<V: View>(_ root: V) -> UIWindow? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            check(false, "scene", "UIWindowScene", "none")
            done()
            return nil
        }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = UIWindow.Level(rawValue: -10)
        w.rootViewController = UIHostingController(rootView: root)
        window = w
        w.isHidden = false
        return w
    }
    static func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let t = view as? T { return t }
        for child in view.subviews {
            if let match = find(type, in: child) { return match }
        }
        return nil
    }
}
#endif
