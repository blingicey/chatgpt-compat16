#if targetEnvironment(simulator)
import UIKit
import SwiftUI

@_silgen_name("cc_chat_leaf")
private func ccChatLeaf(_ kind: Int32, _ type: UnsafeRawPointer, _ table: UnsafeRawPointer,
                        _ second: UInt, _ output: UnsafeMutablePointer<UnsafeRawPointer?>,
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
              Bundle.main.bundleIdentifier == "com.anthropic.claude",
              let offset = MemoryLayout<(Text,Text)>.offset(of: \.1) else { return nil }
        let text: any View.Type = Text.self
        let pair = unsafeBitCast(text, to: TypeAndTable.self)
        var type, table: UnsafeRawPointer?
        guard ccChatLeaf(kind, pair.0, pair.1, UInt(offset), &type, &table) == 1,
              let type, let table else { return nil }
        let view = unsafeBitCast((type, table), to: (any View.Type).self)
        switch kind {
        case 0: return evaluate(view, input: input)
        case 1, 2: return evaluate(view, input: ())
        case 3: return evaluate(view, input: (Text(verbatim: "Local"), Text(verbatim: "2")))
        case 4, 5: return caption(view, human: kind == 4)
        default: return nil
        }
    }
}

// Called from the simulator-only app probe on the main queue. Count getter
// returns separately from mounting, which runs in the actual lifecycle case.
@MainActor @_cdecl("cc_probe_chat_leaves")
public func ccProbeChatLeaves() -> Int32 {
    guard getenv("CC_CLAUDE_PROBE") != nil else { return 0 }
    var passed = 0
    for i: Int32 in 0...5 {
        fputs("[GPTCompat16][pack] local-body \(i) start\n", stderr)
        for _ in 0..<2 {
            if let result = CCChatLeaves.body(i, input: "A **local** line with `code`") {
                withExtendedLifetime(result) { passed += 1 }
            }
        }
        fputs("[GPTCompat16][pack] local-body \(i) completed=\(passed)\n", stderr)
    }
    return passed == 12 ? 1 : 0
}
#endif
