// iOS 17 SwiftUI.UnitCurve (aliased: SwiftUI.UnitCurve -> GPTCompat16.CCUnitCurve). The app only reaches it
// through the metadata accessor and these entry points, so our own layout is fine.
import SwiftUI

public struct CCUnitCurve: Hashable, Sendable {
    // cubic bezier from (0,0) to (1,1); linear is (0,0)-(1,1) control points
    let p1x: Double, p1y: Double, p2x: Double, p2y: Double

    public static func bezier(startControlPoint: UnitPoint, endControlPoint: UnitPoint) -> CCUnitCurve {
        CCUnitCurve(p1x: startControlPoint.x, p1y: startControlPoint.y, p2x: endControlPoint.x, p2y: endControlPoint.y)
    }
    public static var linear: CCUnitCurve { CCUnitCurve(p1x: 0, p1y: 0, p2x: 1, p2y: 1) }
    public static var easeIn: CCUnitCurve { CCUnitCurve(p1x: 0.42, p1y: 0, p2x: 1, p2y: 1) }
    public static var easeOut: CCUnitCurve { CCUnitCurve(p1x: 0, p1y: 0, p2x: 0.58, p2y: 1) }
    public static var easeInOut: CCUnitCurve { CCUnitCurve(p1x: 0.42, p1y: 0, p2x: 0.58, p2y: 1) }

    public var inverse: CCUnitCurve { CCUnitCurve(p1x: p1y, p1y: p1x, p2x: p2y, p2y: p2x) }

    public func value(at progress: Double) -> Double {
        let x = min(max(progress, 0), 1)
        // Endpoints are exact. A caller can use 1 to remove a rendering override.
        if x == 0 || x == 1 { return x }
        func bx(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * p1x + 3 * (1 - t) * t * t * p2x + t * t * t }
        func by(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * p1y + 3 * (1 - t) * t * t * p2y + t * t * t }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<40 {                       // bisection on x(t) = x (monotonic for valid curves)
            t = (lo + hi) / 2
            if bx(t) < x { lo = t } else { hi = t }
        }
        return by(t)
    }

    public static func == (a: CCUnitCurve, b: CCUnitCurve) -> Bool {
        a.p1x == b.p1x && a.p1y == b.p1y && a.p2x == b.p2x && a.p2y == b.p2y
    }
}

extension Animation {
    public static func timingCurve(_ curve: CCUnitCurve, duration: Double) -> Animation {
        .timingCurve(curve.p1x, curve.p1y, curve.p2x, curve.p2y, duration: duration)
    }
}
