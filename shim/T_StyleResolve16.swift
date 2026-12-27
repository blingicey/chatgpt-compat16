#if targetEnvironment(simulator)
import SwiftUI
import UIKit

@_silgen_name("cc_probe_app_styles")
private func ccAppStyles(_ types: UnsafeMutablePointer<UnsafeRawPointer?>, _ cap: Int32) -> Int32

private struct CCAsk16: ShapeStyle {
    func resolve(in values: EnvironmentValues) -> Color { values.colorScheme == .dark ? .yellow : .blue }
}

// The same style through the system's default alone, which is what the app got before.
private struct CCBefore16<S: ShapeStyle>: ShapeStyle {
    let style: S
    func _apply(to shape: inout _ShapeStyle_Shape) { ccStyleDefault16(style, &shape) }
}

private let ccPaper16 = Color(red: 1, green: 0, blue: 1)

@MainActor private func ccRead16(_ image: CGImage?, _ x: CGFloat = 0.5) -> [UInt8] {
    guard let image, let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let bytes = context.data else { return [] }
    let w = CGFloat(image.width), h = CGFloat(image.height)
    context.draw(image, in: CGRect(x: -w * x, y: -h / 2, width: w, height: h))
    return Array(UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt8.self), count: 4))
}

@MainActor private func ccSwatch16<S: ShapeStyle>(_ style: S, _ scheme: ColorScheme) -> [UInt8] {
    ccRead16(ImageRenderer(content: Rectangle().fill(style).frame(width: 12, height: 12)
        .background(ccPaper16).environment(\.colorScheme, scheme)).cgImage)
}

@MainActor private func ccAppSwatch16<S: ShapeStyle>(_ type: S.Type, _ value: UnsafeRawPointer, _ scheme: ColorScheme)
    -> (before: [UInt8], after: [UInt8]) {
    let style = value.assumingMemoryBound(to: S.self).pointee
    return (ccSwatch16(CCBefore16(style: style), scheme), ccSwatch16(style, scheme))
}

private func ccStyleSize16<S: ShapeStyle>(_: S.Type) -> Int { MemoryLayout<S>.size }

private func ccNear16(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    guard a.count == 4, b.count == 4 else { return false }
    for i in 0..<4 where abs(Int(a[i]) - Int(b[i])) > 12 { return false }
    return true
}

@MainActor @_cdecl("cc_selftest_styleresolve")
public func cc_selftest_styleresolve() {
    let log = CCRoundLog("styleresolve", timeout: 25)
    let paper = ccSwatch16(Color.clear, .light)

    var types = [UnsafeRawPointer?](repeating: nil, count: 16)
    let found = Int(ccAppStyles(&types, 16))
    if found >= 0 { log.check(found == 4, "app.count", "four styles of the app", "found=\(found)") }
    else { log.trace("the app's framework is not loaded") }
    let value = UnsafeMutableRawPointer.allocate(byteCount: 64, alignment: 16)
    for case let raw? in types.prefix(max(0, min(found, 16))) {
        let any = unsafeBitCast(raw, to: Any.Type.self)
        let name = String(describing: any)
        guard let type = any as? any ShapeStyle.Type else { log.check(false, name, "a ShapeStyle", "not one"); continue }
        let bytes = ccStyleSize16(type), card = name == "CalpicoCardBackground"
        guard bytes == (card ? 9 : name == "GlobalSearchBackground" ? 1 : 0) else {
            log.check(false, name, "the known layout", "size=\(bytes)")
            continue
        }
        for flag in UInt8(0)...UInt8(bytes == 0 ? 0 : 1) {
            value.initializeMemory(as: UInt8.self, repeating: 0, count: 64)
            if card { value.initializeMemory(as: Color.self, repeating: .green, count: 1) }
            if bytes > 0 { value.storeBytes(of: flag, toByteOffset: bytes - 1, as: UInt8.self) }
            for scheme in [ColorScheme.light, .dark] {
                let p = ccAppSwatch16(type, value, scheme)
                log.check(p.after.count == 4 && p.after != paper && p.before == paper,
                          "\(name).\(flag).\(scheme == .dark ? "dark" : "light")", "drawn now, nothing before",
                          "before=\(p.before) after=\(p.after)")
            }
            if card { value.assumingMemoryBound(to: Color.self).deinitialize(count: 1) }
        }
    }

    // Text itself takes only a Color on iOS 16.
    @MainActor func text(_ tag: String, _ styled: Text, _ color: Color) {
        @MainActor func ink(_ t: Text) -> [UInt8] {
            ccRead16(ImageRenderer(content: t.frame(width: 40, height: 40).background(ccPaper16)
                .environment(\.colorScheme, .light)).cgImage)
        }
        let block = Text("█").font(.system(size: 80))
        let want = ink(block.foregroundColor(color)), got = ink(styled.font(.system(size: 80))), plain = ink(block)
        log.check(got == want && got != plain, "text.\(tag)", "\(want), not plain \(plain)", "\(got)")
    }
    text("placeholder", Text("█").foregroundStyle(CCPlaceholderTextShapeStyle()), Color(uiColor: .placeholderText))
    text("link", Text("█").foregroundStyle(CCLinkShapeStyle()), .accentColor)
    text("blend", Text("█").foregroundStyle(_BlendModeShapeStyle(style: Color.green, blendMode: .plusDarker)), .green)

    // On screen: fill, text and background follow a change of the color scheme.
    let view = HStack(spacing: 0) {
        Rectangle().fill(CCAsk16()).frame(width: 60, height: 60)
        Text("█").font(.system(size: 90)).frame(width: 60, height: 60).foregroundStyle(CCAsk16()).clipped()
        Color.clear.frame(width: 60, height: 60).background(CCAsk16())
    }.background(ccPaper16)
    _ = log.host(view) { w in
        guard let root = w.rootViewController?.view else { log.check(false, "live", "a view", "none"); log.done(); return }
        // A busy simulator may deliver the new traits late, to the system's own views too: wait for the change.
        @MainActor func check(_ tag: String, _ style: UIUserInterfaceStyle, _ tries: Int = 20,
                              then next: @escaping @MainActor () -> Void) {
            let c = CGPoint(x: root.bounds.midX, y: root.bounds.midY)
            let area = CGRect(x: c.x - 90, y: c.y - 30 + (root.safeAreaInsets.top - root.safeAreaInsets.bottom) / 2,
                              width: 180, height: 60)
            let image = UIGraphicsImageRenderer(bounds: area).image { _ in
                root.drawHierarchy(in: root.bounds, afterScreenUpdates: true)
            }.cgImage
            let want = ccSwatch16(style == .dark ? Color.yellow : Color.blue, style == .dark ? .dark : .light)
            let places: [CGFloat] = [1 / 6, 1 / 2, 5 / 6]
            var got: [[UInt8]] = [], near = true
            for x in places {
                let sample = ccRead16(image, x)
                got.append(sample)
                near = near && ccNear16(sample, want)
            }
            if !near && tries > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { check(tag, style, tries - 1, then: next) }
                return
            }
            log.check(near, tag, "fill, text and background in \(want)", "got=\(got) tries left=\(tries)")
            next()
        }
        w.overrideUserInterfaceStyle = .light
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            check("live.light", .light) {
                w.overrideUserInterfaceStyle = .dark
                check("live.dark", .dark) {
                    w.overrideUserInterfaceStyle = .light
                    check("live.back", .light) { value.deallocate(); log.done() }
                }
            }
        }
    }
}
#endif
