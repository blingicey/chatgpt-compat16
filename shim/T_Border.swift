#if targetEnvironment(simulator)
import SwiftUI
import UIKit

@_cdecl("cc_border_original_metadata")
public func ccBorderOriginalMetadata() -> UnsafeRawPointer {
    unsafeBitCast(ButtonBorderShape.self as Any.Type, to: UnsafeRawPointer.self)
}

@_silgen_name("cc_border_registration")
private func ccBorderRegistration() -> Int32

// Match the app's generic constraint check. Avoid a direct use of the SDK's
// ButtonBorderShape : Shape Mc, which would skip the runtime lookup.
@inline(never)
private func ccBorderCast(_ value: Any) -> (any Shape)? {
    value as? any Shape
}

@inline(never)
private func ccBorderAnimation<A: Animatable>(_ value: A) -> Bool {
    A.AnimatableData.self == EmptyAnimatableData.self && value.animatableData.magnitudeSquared == 0
}

@MainActor
private func ccBorderView<S: Shape>(_ shape: S) -> AnyView {
    let ink = Color(.sRGB, red: 1, green: 0, blue: 0, opacity: 1)
    return AnyView(_ShapeView(shape: shape, style: ink, fillStyle: FillStyle())
        .frame(width: 80, height: 44))
}

// Sample only our own test controller's center pixel.
@MainActor
private func ccBorderPainted(_ view: UIView) -> Bool {
    var pixel = [UInt8](repeating: 0, count: 4)
    return pixel.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
        guard let ctx = CGContext(data: raw.baseAddress, width: 1, height: 1,
                                  bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.translateBy(x: -view.bounds.midX, y: -view.bounds.midY)
        view.layer.render(in: ctx)
        return raw[0] > 180 && raw[1] < 90 && raw[2] < 90 && raw[3] > 200
    }
}

@MainActor @_cdecl("cc_selftest_border")
public func cc_selftest_border() {
    let log = CCRoundLog("border")
    let status = ccBorderRegistration()
    log.check(status == 1, "lookup", "registered shim Mc", "status=\(status)")
    guard status == 1 else { log.done(); return }
    let projected = ccBorderCast(ButtonBorderShape.automatic)
    log.check(projected != nil, "cast", "Shape", projected == nil ? "nil" : "dynamic Shape")
    guard let shape = projected else { log.done(); return }
    let animation = ccBorderAnimation(shape)
    log.check(animation, "animation", "EmptyAnimatableData", "\(animation)")
    guard animation else { log.done(); return }
    let frame = CGRect(x: 0, y: 0, width: 80, height: 44)
    let path = shape.path(in: frame)
    log.check(path.boundingRect == frame && path.contains(CGPoint(x: 40, y: 22)),
              "path", "80x44 containing center", "\(path.boundingRect)")
    guard let w = log.host(ccBorderView(shape), staged: true) else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
        let painted = w.rootViewController.map { ccBorderPainted($0.view) } == true
        log.check(painted, "render", "red center pixel", "\(painted)")
        log.done()
    }
}
#endif
