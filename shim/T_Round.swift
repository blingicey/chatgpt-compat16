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
    var onDone: (() -> Void)?
    private var window: UIWindow?
    private let start = DispatchTime.now().uptimeNanoseconds
    private let timeout: Double
    private var timing = false

    init(_ name: String, afterHost: Bool = false, timeout: Double = 7.7) {
        self.name = name
        self.timeout = timeout
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cc_out")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("selftest_\(name).txt")
        if !afterHost { startChecks() }
    }
    private func startChecks() {
        guard !timing else { return }
        timing = true
        watch(from: elapsedMS, cpu: Self.cpuMS, extensions: 3)
    }
    // A loop in the layout keeps this process busy; a starved CI machine does not. Give more time only in the
    // second case, a few times, and record both numbers so that a stall can be told from a loop afterwards.
    private func watch(from began: UInt64, cpu: UInt64, extensions: Int) {
        let since = elapsedMS, used = Self.cpuMS
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [self] in
            guard !finished else { return }
            let wall = elapsedMS - since, busy = Self.cpuMS - used
            if extensions > 0, busy * 3 < wall {
                trace("waiting, idle machine wall=\(wall)ms")
                watch(from: began, cpu: cpu, extensions: extensions - 1)
                return
            }
            check(false, "deadline", "finished checks within \(timeout) s",
                  "checks=\(elapsedMS - began)ms cpu=\(Self.cpuMS - cpu)ms setup=\(began)ms")
            done()
        }
    }
    private static var cpuMS: UInt64 {
        var r = rusage()
        guard getrusage(RUSAGE_SELF, &r) == 0 else { return 0 }
        func ms(_ t: timeval) -> UInt64 { UInt64(t.tv_sec) * 1000 + UInt64(t.tv_usec) / 1000 }
        return ms(r.ru_utime) + ms(r.ru_stime)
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
        let notify = onDone
        onDone = nil
        notify?()
    }
    private var elapsedMS: UInt64 { (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000 }
    func trace(_ stage: String) {
        fputs("[GPTCompat16][selftest:\(name)] \(stage) elapsed=\(elapsedMS)ms cpu=\(Self.cpuMS)ms\n", stderr)
    }
    func host<V: View>(_ root: V, staged: Bool = false,
                       ready: (@MainActor (UIWindow) -> Void)? = nil) -> UIWindow? {
        trace("scene")
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            check(false, "scene", "UIWindowScene", "none")
            done()
            return nil
        }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = UIWindow.Level(rawValue: -10)
        trace("window")
        if staged {
            // Let UIKit finish attaching the low-level test window before
            // SwiftUI creates the lazy list, geometry probes and readers.
            let host = UIHostingController(rootView: AnyView(EmptyView()))
            w.rootViewController = host
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self, weak host] in
                guard let self, !self.finished, let host else { return }
                self.trace("content")
                self.startChecks()
                host.rootView = AnyView(root)
                self.trace("assigned")
                ready?(w)
            }
        } else {
            w.rootViewController = UIHostingController(rootView: root)
        }
        window = w
        trace("host")
        w.isHidden = false
        trace("visible")
        if !staged {
            startChecks()
            ready?(w)
        }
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

// The accessibility hierarchy and UIScrollView can both exist while the
// first SwiftUI layout transaction still has not committed its initial offset.
// Wait for presentation opportunities, independently of the value under test.
// This does not scroll, check for an expected offset, or reset any deadline.
@MainActor
private final class CCInitialLayoutFrames: NSObject {
    private let start = DispatchTime.now().uptimeNanoseconds
    private weak var window: UIWindow?
    private var action: (@MainActor () -> Void)?
    private var frames = 0
    init(_ window: UIWindow, action: @escaping @MainActor () -> Void) {
        self.window = window
        self.action = action
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
    }
    @objc private func tick(_ link: CADisplayLink) {
        guard let window, !window.isHidden else {
            link.invalidate()
            action = nil
            return
        }
        frames += 1
        guard frames >= 3, DispatchTime.now().uptimeNanoseconds - start >= 150_000_000 else { return }
        link.invalidate()
        let perform = action
        action = nil
        DispatchQueue.main.async {
            if !window.isHidden { perform?() }
        }
    }
}

extension CCRoundLog {
    func afterInitialLayout(in window: UIWindow, _ action: @escaping @MainActor () -> Void) {
        trace("await frames")
        _ = CCInitialLayoutFrames(window) { [weak self] in
            guard let self, !self.finished else { return }
            self.trace("rendered frames")
            action()
        }
    }
}
#endif
