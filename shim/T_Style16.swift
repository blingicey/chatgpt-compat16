#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// A normal stored color, then two resolver-only styles. Compare rendered
// samples with a typed reference. Never call through a skipped witness.
private struct CCStored16: ShapeStyle, Hashable {
    let color: Color
    func _apply(to shape: inout _ShapeStyle_Shape) { color._apply(to: &shape) }
}

private struct CCTint16: ShapeStyle {
    func resolve(in values: EnvironmentValues) -> Color {
        values.colorScheme == .dark ? .yellow : .blue
    }
}

private struct CCBlend16: ShapeStyle {
    func resolve(in values: EnvironmentValues) -> _BlendModeShapeStyle<Color> {
        _BlendModeShapeStyle(style: CCTint16().resolve(in: values), blendMode: .difference)
    }
}

@MainActor private func ccPixel16<S: ShapeStyle>(_ style: S, _ scheme: ColorScheme) -> [UInt8] {
    let background: Color = scheme == .dark ? .black : .white
    let content = Rectangle().fill(style).frame(width: 12, height: 12)
        .background(background).environment(\.colorScheme, scheme)
    guard let image = ImageRenderer(content: content).cgImage,
          let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                  bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let bytes = context.data else { return [] }
    context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return Array(UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt8.self), count: 4))
}

@_silgen_name("cc_probe_current_executor")
private func ccProbeExecutor16(_ pointer: UnsafeRawPointer?, _ size: Int) -> Int32

// Return -1 if unavailable, otherwise 2*system + compatibility.
private func ccCurrent16(_ executor: UnownedSerialExecutor) -> Int32 {
    withUnsafeBytes(of: executor) { ccProbeExecutor16($0.baseAddress, $0.count) }
}

private actor CCNative16 {
    func sample() -> Int32 { ccCurrent16(unownedExecutor) }
}

private final class CCOther16: SerialExecutor, @unchecked Sendable {
    private let queue = DispatchQueue(label: "fixture.other")
    func asUnownedSerialExecutor() -> UnownedSerialExecutor {
        UnownedSerialExecutor(ordinary: self)
    }
    func enqueue(_ job: UnownedJob) {
        queue.async { job.runSynchronously(on: self.asUnownedSerialExecutor()) }
    }
}

@MainActor @_cdecl("cc_selftest_style16")
public func cc_selftest_style16() {
    let log = CCRoundLog("style16", timeout: 25)
    for scheme in [ColorScheme.light, .dark] {
        var values = EnvironmentValues()
        values.colorScheme = scheme
        let tone = CCTint16().resolve(in: values)
        let direct = ccPixel16(tone, scheme)
        let stored = ccPixel16(cc_Color_init_resolvableStyle(CCStored16(color: tone)), scheme)
        let blend = ccPixel16(CCBlend16().resolve(in: values), scheme)
        let background = ccPixel16(Color.clear, scheme)
        let tag = scheme == .dark ? "dark" : "light"
        log.check(direct.count == 4 && direct != background && direct == stored,
                  "stored.\(tag)", "visible stored color", "native=\(direct) stored=\(stored)")
        log.check(blend.count == 4 && blend != background,
                  "blend.\(tag)", "visible typed blend", "typed=\(blend) bg=\(background)")
        // These pass through SwiftUI's system _apply implementation. Report
        // differences separately from the stored-color compatibility entry.
        let tintDefault = ccPixel16(CCTint16(), scheme)
        let blendDefault = ccPixel16(CCBlend16(), scheme)
        log.trace("resolver.\(tag) color=\(tintDefault) match=\(tintDefault == direct) blend=\(blendDefault) match=\(blendDefault == blend)")
    }
    let main = MainActor.shared.unownedExecutor
    let onMain = ccCurrent16(main)
    log.check(onMain >= 0 && onMain & 1 == 1, "main", "main accepted", "code=\(onMain)")
    let a = DispatchQueue(label: "fixture.a"), b = DispatchQueue(label: "fixture.b")
    let key = DispatchSpecificKey<Int>()
    a.setSpecific(key: key, value: 1)
    b.setSpecific(key: key, value: 2)
    let first = a.__cc_asUnownedSerialExecutor()
    let second = b.__cc_asUnownedSerialExecutor()
    let native = CCNative16(), other = CCOther16()
    let outside = ccCurrent16(native.unownedExecutor)
    Task { @MainActor in
        let inside = await native.sample()
        log.check(inside == 3, "actor", "native executor accepted by both", "inside=\(inside) outside=\(outside)")
        a.async {
            let location = DispatchQueue.getSpecific(key: key) ?? -1
            let same = ccCurrent16(first), different = ccCurrent16(second)
            let wrongMain = ccCurrent16(main)
            let unknown = ccCurrent16(other.asUnownedSerialExecutor())
            let child = DispatchQueue(label: "fixture.child", target: a)
            child.async {
                let target = ccCurrent16(first)
                DispatchQueue.main.async {
                    log.check(target >= 0 && target & 1 == 1, "queue.target", "serial target accepted", "code=\(target)")
                    log.check(location == 1 && same >= 0 && same & 1 == 1, "queue.same",
                              "running on own queue", "location=\(location) code=\(same)")
                    log.check(location == 1 && different == 0, "queue.other",
                              "other serial queue rejected", "location=\(location) code=\(different)")
                    log.check(wrongMain == 0, "queue.main", "main rejected off main", "code=\(wrongMain)")
                    log.trace("unknown code=\(unknown) outsideActor=\(outside)")
                    log.check(unknown >= 0 && unknown & 1 == 1 && outside >= 0 && outside & 1 == 1,
                              "fallback", "unknown executors retain previous behavior", "unknown=\(unknown) actor=\(outside)")
                    withExtendedLifetime((a, b, other, native, child)) { log.done() }
                }
            }
        }
    }
}
#endif
