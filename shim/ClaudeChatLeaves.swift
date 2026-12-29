#if targetEnvironment(simulator)
import UIKit
import SwiftUI

@_silgen_name("cc_chat_leaf")
private func ccChatLeaf(_ kind: Int32, _ type: UnsafeRawPointer, _ table: UnsafeRawPointer,
                        _ second: Int, _ third: Int, _ fourth: Int, _ output: UnsafeMutablePointer<UnsafeRawPointer?>,
                        _ witness: UnsafeMutablePointer<UnsafeRawPointer?>) -> Int32

@_silgen_name("cc_chat_make_caption")
private func ccChatMakeCaption(_ dest: UnsafeMutableRawPointer, _ size: UInt, _ human: Int32) -> Int32

@_cdecl("cc_chat_label_fields")
func ccChatLabelFields(_ dest: UnsafeMutableRawPointer, _ icon: UnsafeRawPointer,
                       _ optional: UnsafeMutableRawPointer, _ human: Int32) -> Int32 {
    func put<T>(_ type: T.Type) -> Int32 {
        guard MemoryLayout<T?>.size == 5, MemoryLayout<T?>.alignment == 4 else { return 0 }
        optional.assumingMemoryBound(to: T?.self).initialize(to: nil)
        dest.assumingMemoryBound(to: String.self).initialize(to: human != 0 ? "Prompt" : "Answer")
        return 1
    }
    return _openExistential(unsafeBitCast(icon, to: Any.Type.self), do: put)
}

// Only the audited inert view layouts of MAIN 1.261223.19 are accepted.
// Use the compiler's SwiftUI.View dispatch for the getter and for destroying
// the returned value. Do not guess the layout of an opaque Body.
@MainActor enum CCChatLeaves {
    private typealias TypeAndTable = (UnsafeRawPointer, UnsafeRawPointer)
    private static func caption<V: View>(_ type: V.Type, human: Bool) -> AnyView? {
        guard V.Body.self != Never.self else { return nil }
        let p = UnsafeMutablePointer<V>.allocate(capacity: 1)
        defer { p.deallocate() }
        guard ccChatMakeCaption(p, UInt(MemoryLayout<V>.size), human ? 1 : 0) == 1 else { return nil }
        let row = p.move()
        return AnyView(row.body)
    }
    private static func evaluate<V: View, S>(_ type: V.Type, input: S) -> AnyView? {
        guard MemoryLayout<V>.size == MemoryLayout<S>.size,
              MemoryLayout<V>.stride == MemoryLayout<S>.stride,
              MemoryLayout<V>.alignment == MemoryLayout<S>.alignment,
              V.Body.self != Never.self else { return nil }
        let value = unsafeBitCast(input, to: V.self)
        return AnyView(value.body)
    }

    static func body(_ kind: Int32, input: String = "") -> AnyView? {
        guard MemoryLayout<any View.Type>.size == MemoryLayout<TypeAndTable>.size,
              ["com.anthropic.claude", "org.compat16.resigned.claude"].contains(Bundle.main.bundleIdentifier ?? "") else { return nil }
        var content: any View.Type = Text.self
        var second = 0, third = 0, fourth = 0
        if kind == 3 { second = MemoryLayout<Text>.stride }
        if kind == 6 {
            typealias Bubble = (Color, Text, Bool, Bool)
            guard let x = MemoryLayout<Bubble>.offset(of: \.1),
                  let y = MemoryLayout<Bubble>.offset(of: \.2),
                  let z = MemoryLayout<Bubble>.offset(of: \.3) else { return nil }
            (second, third, fourth) = (x, y, z)
        }
        if kind == 7 {
            content = AnyView.self
            guard let x = MemoryLayout<(HorizontalEdge, AnyView)>.offset(of: \.1) else { return nil }
            second = x
        }
        let pair = unsafeBitCast(content, to: TypeAndTable.self)
        var type, table: UnsafeRawPointer?
        guard ccChatLeaf(kind, pair.0, pair.1, second, third, fourth, &type, &table) == 1,
              let type, let table else { return nil }
        let view = unsafeBitCast((type, table), to: (any View.Type).self)
        switch kind {
        case 0: return evaluate(view, input: input)
        case 1, 2: return evaluate(view, input: ())
        case 3: return evaluate(view, input: (Text(verbatim: "Local"), Text(verbatim: "2")))
        case 4, 5: return caption(view, human: kind == 4)
        case 6: return evaluate(view, input: (Color.gray, Text(verbatim: input), false, false))
        case 7:
            guard let bubble = body(6, input: input) else { return nil }
            return evaluate(view, input: (HorizontalEdge.trailing, bubble))
        default: return nil
        }
    }
}

@_silgen_name("cc_chat_code_mark")
private func ccChatCodeMark() -> UnsafeRawPointer?

@MainActor @_cdecl("cc_probe_chat_code")
public func ccProbeChatCode() -> Int32 {
    guard let metadata = ccChatCodeMark(),
          let marker = unsafeBitCast(metadata, to: Any.Type.self) as? any CCTextAttribute.Type else { return 0 }
    @MainActor func check<T: CCTextAttribute>(_ type: T.Type) -> Bool {
        guard MemoryLayout<T>.size == 0, MemoryLayout<T>.alignment == 1 else { return false }
        let prefix = Text(verbatim: "Before "), suffix = Text(verbatim: " after")
        let sample = Text(verbatim: "iiiiiiii")
        let mark = unsafeBitCast((), to: T.self)
        let actual = prefix + sample.customAttribute(mark) + suffix
        let mono: Text
        if #available(iOS 16.4, *) { mono = sample.g16_monospaced(true) }
        else if #available(iOS 16.1, *) { mono = sample.g16_fontDesign(.monospaced) }
        else { mono = sample.font(.system(.body, design: .monospaced)) }
        let expected = prefix + mono + suffix
        let plain = prefix + sample + suffix
        let width = ImageRenderer(content: actual).cgImage?.width ?? 0
        let plainWidth = ImageRenderer(content: plain).cgImage?.width ?? 0
        fputs("[GPTCompat16][pack] code match=\(actual == expected) widths=\(width)/\(plainWidth)\n", stderr)
        guard actual == expected, actual != plain, width > plainWidth, plainWidth > 0 else { return false }
        guard #available(iOS 16.1, *) else { return true }

        // Equal advances for narrow and wide glyphs, larger advances at
        // larger sizes, and more ink for the same glyphs in a heavier face.
        @MainActor func measure(_ glyphs: String, _ size: CGFloat, _ weight: Font.Weight) -> (width: Int, ink: Int) {
            let styled = Text(verbatim: glyphs).font(.system(size: size, weight: weight)).customAttribute(mark)
            guard let image = ImageRenderer(content: styled).cgImage,
                  let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                  let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return (0, 0) }
            let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            ctx.clear(bounds)
            ctx.draw(image, in: bounds)
            return withExtendedLifetime(ctx) {
                var ink = 0
                for i in stride(from: 3, to: image.width * image.height * 4, by: 4) { ink += Int(pixels[i]) }
                return (image.width, ink)
            }
        }
        let small = measure("iiiiiiii", 13, .heavy)
        let large = measure("iiiiiiii", 31, .heavy)
        let wide = measure("WWWWWWWW", 31, .heavy)
        let thin = measure("iiiiiiii", 31, .light)
        fputs("[GPTCompat16][pack] code sizes=\(small.width)/\(large.width)/\(wide.width) ink=\(thin.ink)/\(large.ink)\n", stderr)
        return small.width > 0 && large.width > small.width && abs(large.width - wide.width) <= 1
            && thin.ink > 0 && large.ink > thin.ink
    }
    return check(marker) ? 1 : 0
}

// Called from the simulator-only app probe on the main queue. Count getter
// returns separately from mounting, which runs in the actual lifecycle case.
@MainActor @_cdecl("cc_probe_chat_leaves")
public func ccProbeChatLeaves() -> Int32 {
    guard getenv("CC_CLAUDE_PROBE") != nil else { return 0 }
    var passed = 0
    for i: Int32 in 0...7 {
        fputs("[GPTCompat16][pack] local-body \(i) start\n", stderr)
        for _ in 0..<2 {
            if let result = CCChatLeaves.body(i, input: "A **local** line with `code`") {
                withExtendedLifetime(result) { passed += 1 }
            }
        }
        fputs("[GPTCompat16][pack] local-body \(i) completed=\(passed)\n", stderr)
    }
    return passed == 16 ? 1 : 0
}
#endif
