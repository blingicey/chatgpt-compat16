#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCFrameMark: UIView {}
private struct CCFrameMarker: UIViewRepresentable {
    let key: Int
    func makeUIView(context: Context) -> CCFrameMark {
        let view = CCFrameMark()
        view.tag = key
        return view
    }
    func updateUIView(_ view: CCFrameMark, context: Context) {}
}
private final class CCFrameReport: ObservableObject {
    @Published var width: CGFloat = 264
}

private struct CCFrameScreen: View {
    @ObservedObject var report: CCFrameReport
    private func tile(_ key: Int) -> some View {
        Color.blue.background(CCFrameMarker(key: key))
    }
    var body: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    tile(1).ccContainerRelativeFrame(.horizontal)
                    tile(2).ccContainerRelativeFrame(.horizontal, alignment: .leading) { value, axis in
                        axis == .horizontal ? value / 4 : 0
                    }
                    tile(3).ccContainerRelativeFrame(.horizontal, count: 3, span: 2, spacing: 6)
                }.frame(height: 48)
            }.frame(width: report.width, height: 48)
            ScrollView {
                tile(4).frame(width: 84).ccContainerRelativeFrame(.vertical)
            }.frame(width: 84, height: 136)
        }
    }
}

// Check rendered children, not a separate copy of the sizing formula.
@MainActor @_cdecl("cc_selftest_relativeframe")
public func cc_selftest_relativeframe() {
    let log = CCRoundLog("relativeframe", afterHost: true), report = CCFrameReport()
    _ = log.host(CCFrameScreen(report: report), staged: true) { w in
        @MainActor func inspect(_ stage: String, _ expected: [CGFloat]) {
            var frames = [Int: CGSize]()
            @MainActor func collect(_ v: UIView) {
                if let m = v as? CCFrameMark { frames[m.tag] = m.bounds.size }
                v.subviews.forEach { collect($0) }
            }
            collect(w)
            for (index, length) in expected.enumerated() {
                let size = frames[index + 1] ?? .zero
                let actual = index == 3 ? size.height : size.width
                let cross = index == 3 ? size.width : size.height
                log.check(abs(actual - length) < 1 && abs(cross - (index == 3 ? 84 : 48)) < 1,
                          "\(stage)\(index+1)", "\(length)", "\(size)")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
            log.afterInitialLayout(in: w) {
                inspect("initial", [264,66,174,136])
                report.width = 324
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    log.afterInitialLayout(in: w) {
                        inspect("resize", [324,81,214,136])
                        log.done()
                    }
                }
            }
        }
    }
}
#endif
