#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCToggleLabelMarker: UILabel {}

private struct CCToggleLabel: UIViewRepresentable {
    let index: Int
    func makeUIView(context: Context) -> CCToggleLabelMarker { CCToggleLabelMarker() }
    func updateUIView(_ label: CCToggleLabelMarker, context: Context) {
        label.tag = index
        label.text = "Label \(index)"
    }
}

private final class CCToggleReport {
    var changes: [Int] = []
}

private struct CCToggleCases: View {
    let report: CCToggleReport
    private func row(_ index: Int) -> some View {
        Toggle(isOn: Binding(get: { false }, set: { if $0 { report.changes.append(index) } })) {
            CCToggleLabel(index: index).frame(width: 100, height: 28)
        }.toggleStyle(.switch)
    }
    var body: some View {
        VStack(spacing: 16) {
            row(1).labelsVisibility(.hidden)
            row(2).labelsVisibility(.visible)
            row(3).labelsVisibility(.automatic)
            row(4).labelsHidden()
        }.frame(width: 240)
    }
}

@MainActor @_cdecl("cc_selftest_labelvisibility")
public func cc_selftest_labelvisibility() {
    let log = CCRoundLog("labelvisibility", afterHost: true), report = CCToggleReport()
    _ = log.host(CCToggleCases(report: report), staged: true) { window in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            log.afterInitialLayout(in: window) {
                var labels = [Int](), controls = [UISwitch]()
                @MainActor func collect(_ view: UIView) {
                    guard !view.isHidden, view.alpha > 0.01, view.window === window else { return }
                    if !view.bounds.isEmpty, view.convert(view.bounds, to: window).intersects(window.bounds) {
                        if let marker = view as? CCToggleLabelMarker { labels.append(marker.tag) }
                        if let control = view as? UISwitch { controls.append(control) }
                    }
                    view.subviews.forEach { collect($0) }
                }
                collect(window)
                log.check(!labels.contains(4), "native", "native label hidden", "\(labels)")
                log.check(!labels.contains(1), "hidden", "label 1 hidden", "\(labels)")
                log.check(labels.contains(2), "visible", "label 2 visible", "\(labels)")
                log.check(labels.contains(3), "automatic", "label 3 visible", "\(labels)")
                log.check(controls.count == 4, "controls", "four visible switches", "\(controls.count)")
                let first = controls.min {
                    $0.convert($0.bounds, to: window).midY < $1.convert($1.bounds, to: window).midY
                }
                first?.setOn(true, animated: false)
                first?.sendActions(for: .valueChanged)
                log.check(first?.isEnabled == true && report.changes == [1],
                          "action", "first toggle only", "\(report.changes)")
                log.done()
            }
        }
    }
}
#endif
