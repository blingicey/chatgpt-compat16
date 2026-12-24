#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// The actual SwiftUI.Path is returned indirectly. Keep creation of the
// frozen value in the real SDK module, forwarding only the output buffer.
@_silgen_name("cc_border_make_path")
public func ccBorderMakePath(_ rect: CGRect) -> SwiftUI.Path {
    RoundedRectangle(cornerRadius: min(8, max(0, min(rect.width, rect.height) / 2)),
                     style: .continuous).path(in: rect)
}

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

@MainActor @inline(never)
private func ccBorderViewCast(_ value: Any) -> (any View)? {
    value as? any View
}

@MainActor @inline(never)
private func ccReadViewBody<V: View>(_ view: V) -> Any {
    // Force View's associated type and witness. A Shape-only call can
    // statically select the SDK's extension instead.
    view.body
}

@MainActor @inline(never)
private func ccBorderBody<S: Shape>(_ value: S) -> Bool {
    ccReadViewBody(value) is _ShapeView<S, ForegroundStyle>
}

@inline(never)
private func ccBorderRole<S: Shape>(_ value: S) -> Bool {
    if case .fill = S.role { return true }
    return false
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

@MainActor
private func ccBorderDirectView<V: View>(_ value: V) -> AnyView {
    let ink = Color(.sRGB, red: 0, green: 1, blue: 0, opacity: 1)
    return AnyView(value.foregroundStyle(ink).frame(width: 80, height: 44))
}

// Sample only our own test controller's center pixel.
@MainActor
private func ccBorderPainted(_ view: UIView, green: Bool = false) -> Bool {
    var pixel = [UInt8](repeating: 0, count: 4)
    return pixel.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
        guard let ctx = CGContext(data: raw.baseAddress, width: 1, height: 1,
                                  bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.translateBy(x: -view.bounds.midX, y: -view.bounds.midY)
        view.layer.render(in: ctx)
        return raw[green ? 1 : 0] > 180 && raw[green ? 0 : 1] < 90 &&
               raw[2] < 90 && raw[3] > 200
    }
}

@MainActor @_cdecl("cc_selftest_border")
public func cc_selftest_border() {
    let log = CCRoundLog("border")
    let status = ccBorderRegistration()
    log.check(status == 1, "lookup", "registered shim Mc", "status=\(status)")
    guard status == 1 else { log.done(); return }
    let original = ButtonBorderShape.automatic
    let projected = ccBorderCast(original)
    log.check(projected != nil, "cast", "Shape", projected == nil ? "nil" : "dynamic Shape")
    guard let shape = projected else { log.done(); return }
    let animation = ccBorderAnimation(shape)
    log.check(animation, "animation", "EmptyAnimatableData", "\(animation)")
    guard animation else { log.done(); return }
    let frame = CGRect(x: 0, y: 0, width: 80, height: 44)
    let fills = ccBorderRole(shape)
    log.check(fills, "role", "fill", fills ? "fill" : "non-fill")
    let size = shape.sizeThatFits(ProposedViewSize(frame.size))
    log.check(size == frame.size, "size", "80x44", "\(size)")
    let path = shape.path(in: frame)
    log.check(path.boundingRect == frame && path.contains(CGPoint(x: 40, y: 22)),
              "path", "80x44 containing center", "\(path.boundingRect)")
    let view = ccBorderViewCast(original)
    log.check(view != nil, "castView", "View", view == nil ? "nil" : "dynamic View")
    guard let view else { log.done(); return }
    let body = ccBorderBody(shape)
    log.check(body, "body", "_ShapeView<Self, ForegroundStyle>", "\(body)")
    guard body else { log.done(); return }
    _ = log.host(ccBorderView(shape), staged: true) { w in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
            guard let host = w.rootViewController as? UIHostingController<AnyView> else {
                log.check(false, "render", "UIHostingController", "none")
                log.done()
                return
            }
            let painted = ccBorderPainted(host.view)
            log.check(painted, "render", "red center pixel", "\(painted)")
            host.rootView = ccBorderDirectView(view)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
                let direct = ccBorderPainted(host.view, green: true)
                log.check(direct, "renderView", "green center pixel", "\(direct)")
                log.done()
            }
        }
    }
}
#endif
