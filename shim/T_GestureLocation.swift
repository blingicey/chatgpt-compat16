#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Simulate the touch sample only. SwiftUI mounts the real gesture host, and
// UIKit converts between its local frame and the containing window.
private final class CCLocationPan: UIPanGestureRecognizer {
    weak var source: UIView?
    let sample = CGPoint(x: 19, y: 27)
    override func location(in view: UIView?) -> CGPoint {
        source?.convert(sample, to: view) ?? .zero
    }
    override func velocity(in view: UIView?) -> CGPoint { CGPoint(x: 4, y: 17) }
    override func translation(in view: UIView?) -> CGPoint { CGPoint(x: 8, y: 9) }
}

private final class CCLocationReport {
    var coordinator, creation, update: CCUIGestureRecognizerRepresentableCoordinateSpaceConverter?
}

private struct CCLocationGesture: CCUIGestureRecognizerRepresentable {
    typealias Coordinator = CCUIGestureRecognizerRepresentableCoordinateSpaceConverter
    typealias UIGestureRecognizerType = CCLocationPan
    let report: CCLocationReport
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { converter }
    func makeUIGestureRecognizer(context: Context) -> CCLocationPan {
        report.coordinator = context.coordinator
        report.creation = context.converter
        return CCLocationPan(target: nil, action: nil)
    }
    func updateUIGestureRecognizer(_ recognizer: CCLocationPan, context: Context) {
        report.update = context.converter
    }
}

@MainActor @_cdecl("cc_selftest_gesturelocation")
public func cc_selftest_gesturelocation() {
    let log = CCRoundLog("gesturelocation", afterHost: true), report = CCLocationReport()
    let root = Color.blue.frame(width: 140, height: 86)
        .gesture(CCLocationGesture(report: report))
    _ = log.host(root, staged: true) { window in
        log.afterInitialLayout(in: window) {
            guard let anchor = CCRoundLog.find(CCGestureAnchorView.self, in: window),
                  let pan = anchor.recognizer as? CCLocationPan,
                  pan.view?.window === window else {
                log.check(false, "mount", "attached recognizer", "missing")
                log.done()
                return
            }
            pan.source = anchor
            let global = anchor.convert(pan.sample, to: window)
            log.check(anchor.bounds.contains(pan.sample) && global != pan.sample,
                      "spaces", "distinct frames", "\(pan.sample) -> \(global)")
            for (label, value) in [("coordinator", report.coordinator), ("creation", report.creation),
                                   ("update", report.update)] {
                let p = value?.location(in: CCLocalCoordinateSpace())
                let q = value?.location(in: CCGlobalCoordinateSpace())
                log.check(p == pan.sample && q == global, label, "local and global locations",
                          "local=\(p ?? .zero) global=\(q ?? .zero)")
                let v = value?.velocity(in: CCLocalCoordinateSpace())
                let t = value?.translation(in: CCLocalCoordinateSpace())
                log.check(v == pan.velocity(in: anchor) && t == pan.translation(in: anchor),
                          "\(label)Pan", "velocity and translation", "\(v ?? .zero) \(t ?? .zero)")
            }
            log.done()
        }
    }
}
#endif
