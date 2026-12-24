#if targetEnvironment(simulator)
import UIKit
import SwiftUI
import Observation

// Resolve the shim overload against the iOS 16 deployment target. At the
// iOS 17 declaration site used to type-check Observation, the SDK has
// another overload with precisely the same signature.
private extension View {
    func ccStreamAnchor() -> some View { defaultScrollAnchor(.bottom) }
}

@available(iOS 17.0, *)
private final class CCStreamText: Observable, @unchecked Sendable {
    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var text = ""
    static let fragment = "abc "
    var value: String {
        registrar.access(self, keyPath: \.value)
        lock.lock(); defer { lock.unlock() }
        return text
    }
    func append() {
        registrar.withMutation(of: self, keyPath: \.value) {
            lock.lock(); text += Self.fragment; lock.unlock()
        }
    }
}

private final class CCStreamMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var last = "", count = 0, interpolations = 0
    func record(_ value: String) {
        lock.lock(); defer { lock.unlock() }
        if value != last { count += 1; last = value }
    }
    func frame() {
        lock.lock(); interpolations += 1; lock.unlock()
    }
    func snapshot() -> (String, Int, Int) {
        lock.lock(); defer { lock.unlock() }
        return (last, count, interpolations)
    }
}

private struct CCStreamRotation: AnimatableModifier {
    let meter: CCStreamMeter
    var animatableData: Double
    func body(content: Content) -> some View {
        if animatableData > 0 && animatableData < 1 { meter.frame() }
        return content.rotationEffect(.degrees(360 * animatableData))
    }
}

private struct CCStreamActivity: View {
    let meter: CCStreamMeter
    @State private var rotating = false
    var body: some View {
        Rectangle().frame(width: 16, height: 5)
            .modifier(CCStreamRotation(meter: meter, animatableData: rotating ? 1 : 0))
            .onAppear {
                withAnimation(.linear(duration: 0.8).repeatForever(autoreverses: false)) { rotating = true }
            }
    }
}

@available(iOS 17.0, *)
private struct CCStreamRow: View {
    let model: CCStreamText
    let meter: CCStreamMeter
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let value = model.value
        meter.record(value)
        return Text(verbatim: value)
            .foregroundColor(scheme == .light ? .black : .white)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@available(iOS 17.0, *)
private struct CCStreamRoot: View {
    let model: CCStreamText
    let meter: CCStreamMeter
    var body: some View {
        VStack {
            CCStreamActivity(meter: meter)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(0..<40) { i in Text("Row \(i)").frame(height: 44) }
                    CCStreamRow(model: model, meter: meter).frame(minHeight: 40)
                }
            }
            .ccStreamAnchor()
            CCObsPumpView()
        }
    }
}

@available(iOS 17.0, *)
@MainActor enum CCObsStream {
    static func start() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            CCTLog.emit("FAIL stream no UIWindowScene"); return
        }
        let model = CCStreamText(), meter = CCStreamMeter()
        let window = UIWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: -10)
        window.rootViewController = UIHostingController(rootView: CCStreamRoot(model: model, meter: meter))
        window.isHidden = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard let scroller = CCRoundLog.find(UIScrollView.self, in: window) else {
                CCTLog.emit("FAIL stream no UIScrollView")
                window.isHidden = true
                window.rootViewController = nil
                return
            }
            let before = ccObsTestStats(), rebuilds = ccTestRebuildCount
            let h0 = scroller.contentSize.height
            @MainActor func gap() -> CGFloat {
                abs(scroller.contentSize.height + scroller.adjustedContentInset.bottom
                    - scroller.bounds.height - scroller.contentOffset.y)
            }
            let initialGap = gap()
            var maxGap = initialGap
            let producer = DispatchQueue(label: "cc.obs.test.stream")
            let start = DispatchTime.now()
            CCTLog.emit("stream start ticks=600 fps=30 height=\(h0) gap=\(initialGap)")
            for tick in 1...600 {
                producer.asyncAfter(deadline: start + Double(tick) / 30) { model.append() }
            }
            for i in 1...100 {
                DispatchQueue.main.asyncAfter(deadline: start + Double(i) * 0.2) {
                    maxGap = max(maxGap, gap())
                    if i % 25 == 0 {
                        let (text, count, frames) = meter.snapshot()
                        CCTLog.emit("stream t=\(i / 5) bytes=\(text.utf8.count) renders=\(count) frames=\(frames) gap=\(gap())")
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: start + 21.0) {
                let after = ccObsTestStats()
                let (seen, count, frames) = meter.snapshot()
                let expected = String(repeating: CCStreamText.fragment, count: 600)
                let growth = scroller.contentSize.height - h0
                let root = ccTestRebuildCount - rebuilds
                // One new line can be between layout and the next offset
                // correction when sampled. Require the final offset exactly.
                let passed = seen == expected && model.value == expected && count >= 120
                    && initialGap < 3 && maxGap < 35 && gap() < 3 && growth > 300
                    && frames > 60 && root == 0 && after[5] > before[5] && after[0] > before[0]
                CCTLog.emit("\(passed ? "PASS" : "FAIL") stream bytes=\(seen.utf8.count)/\(model.value.utf8.count) renders=\(count) frames=\(frames) growth=\(growth) maxGap=\(maxGap) finalGap=\(gap()) rebuilds=\(root) rootReads=\(after[4] - before[4]) flips=\(after[5] - before[5]) pump=\(after[0] - before[0]) direct=\(after[1] - before[1])")
                window.isHidden = true
                window.rootViewController = nil
                window.windowScene = nil
            }
        }
    }
}
#endif
