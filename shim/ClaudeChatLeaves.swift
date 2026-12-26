#if targetEnvironment(simulator)
import UIKit
import SwiftUI

@_silgen_name("cc_chat_leaf")
private func ccChatLeaf(_ kind: Int32, _ type: UnsafeRawPointer, _ table: UnsafeRawPointer,
                        _ second: UInt, _ output: UnsafeMutablePointer<UnsafeRawPointer?>,
                        _ witness: UnsafeMutablePointer<UnsafeRawPointer?>) -> Int32

// Only these four inert view layouts of MAIN 1.261223.19 are accepted.
// Use the compiler's SwiftUI.View dispatch for the getter and for destroying
// the returned value. Do not guess the layout of an opaque Body.
@MainActor enum CCChatLeaves {
    private typealias TypeAndTable = (UnsafeRawPointer, UnsafeRawPointer)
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
    for i: Int32 in 0...3 {
        fputs("[GPTCompat16][pack] local-body \(i) start\n", stderr)
        for _ in 0..<2 {
            if let result = CCChatLeaves.body(i, input: "A **local** line with `code`") {
                withExtendedLifetime(result) { passed += 1 }
            }
        }
        fputs("[GPTCompat16][pack] local-body \(i) completed=\(passed)\n", stderr)
    }
    return passed == 8 ? 1 : 0
}
#endif
