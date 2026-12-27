#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Charts

private struct ClaudeMarker: CCTextAttribute { let id: Int }

@MainActor @_cdecl("cc_selftest_claudeui")
public func cc_selftest_claudeui() {
    let log = CCRoundLog("claudeui", afterHost: true)
    let base = Color.blue
    let spacing = base.listSectionSpacing(CGFloat(6))
    typealias Expected = ModifiedContent<ModifiedContent<Color, _TraitWritingModifier<CCListSectionSpacingTraitKey>>,
                                         _EnvironmentKeyWritingModifier<CCListSectionSpacing?>>
    log.check(type(of: spacing) == Expected.self, "spacing",
              "trait + environment", String(reflecting: type(of: spacing)))
    var environment = EnvironmentValues()
    environment.labelsVisibility = .hidden
    environment.isSceneCaptured = true
    let h = environment.labelsVisibility == .hidden && environment.isSceneCaptured
    environment.labelsVisibility = .visible
    environment.isSceneCaptured = false
    log.check(h && environment.labelsVisibility == .visible && !environment.isSceneCaptured,
              "environment", "both keys round trip", "hidden/captured=\(h)")

    let fill = _ShapeView(shape: Rectangle(), style: Color.blue)
    @MainActor func shape<V: CCShapeView>(_ v: V) -> V.Content { v.shape }
    let box = CGRect(x: 0, y: 0, width: 64, height: 64)
    let rect: Rectangle = shape(fill)
    let border = CCStrokeBorderShapeView(shape: rect, style: Color.red,
        strokeStyle: StrokeStyle(lineWidth: 2), isAntialiased: true, background: fill)
    let outer = shape(border).path(in: box)
    let ring = outer.subtracting(Path(box.insetBy(dx: 8, dy: 8)), eoFill: false).normalized(eoFill: true)
    log.check(ring.contains(CGPoint(x: 4, y: 4)) && !ring.contains(CGPoint(x: 32, y: 32)),
              "shape", "outer ring only", "\(ring.boundingRect)")
    log.check(rect.ccShapeDirection() == .fixed, "direction", "fixed", "default shape witness fallback")

    let linear = CCColorResolved(colorSpace: .sRGBLinear, red: 0.5, green: 0, blue: 0, opacity: 0.75)
    let srgb = CCColorResolved(colorSpace: .sRGB, red: 0.5, green: 0, blue: 0, opacity: 0.75)
    let stride = MemoryLayout<CCColorResolved>.stride
    let bytes = MemoryLayout<CCMeshGradient.BezierPoint>.size
    log.check(stride == 16 && bytes == 40 && linear.linearRed == 0.5 &&
              abs(srgb.linearRed - 0.21404) < 0.0001 && srgb.opacity == 0.75,
              "colors", "4 floats, 5 SIMD2, correct linearization", "\(stride),\(bytes),\(srgb.linearRed)")
    let mesh = CCMeshGradient(width: 2, height: 2,
        locations: .points([.init(0, 0), .init(1, 0), .init(0, 1), .init(1, 1)]),
        colors: .colors([.red, .blue, .orange, .purple]), background: .black,
        smoothsColors: true, colorSpace: .device)
    let magic = CCReplaceSymbolEffect.upUp.wholeSymbol.magic(fallback: .downUp)
    log.check(mesh.stops.count == 4 && magic.configuration == CCReplaceSymbolEffect.downUp.configuration,
              "paint", "all color stops and fallback", "count=\(mesh.stops.count)")

    let run = CCTextLayout.Run()
    let slice = CCTextLayout.RunSlice(run: run, indices: 0..<0)
    // Xcode 16.4 crashes when both associated types are constrained to
    // RunSlice. Check those same types at the call sites instead.
    func emptySlice<C: RandomAccessCollection>(_ source: C) -> C.SubSequence {
        source[source.startIndex..<source.endIndex]
    }
    let first: CCTextLayout.RunSlice = emptySlice(run)
    let second: CCTextLayout.RunSlice = emptySlice(first)
    let element: CCTextLayout.RunSlice? = run.first
    let bounds = MemoryLayout<CCTextLayout.TypographicBounds>.size
    let options = MemoryLayout<CCTextLayout.DrawingOptions>.size
    log.check(element == nil && first == slice && second == slice &&
              bounds == 48 && options == 4, "runSlice", "SDK slice and 48/4 bytes", "\(bounds)/\(options)")
    var library = Dl_info()
    _ = dladdr(#dsohandle, &library)
    let handle = library.dli_fname.flatMap { dlopen($0, RTLD_NOLOAD | RTLD_LAZY) }
    let wp = handle.flatMap { dlsym($0, "$s7SwiftUI4TextV9LayoutKeyVAA010PreferenceE0AAWP") }
    let mc = handle.flatMap { dlsym($0, "$s11GPTCompat1615CCTextLayoutKeyV7SwiftUI010PreferenceD0AAMc") }
    let resolved = mc != nil && wp?.load(as: UInt.self) == UInt(bitPattern: mc)
    log.check(resolved, "layoutKey", "PreferenceKey WP has our descriptor", "filled=\(resolved)")
    if let handle { dlclose(handle) }
    let text = Text(verbatim: "sample")
    let tagged = text.customAttribute(ClaudeMarker(id: 3))
    log.check(text == tagged && run[ClaudeMarker.self] == nil && slice.typographicBounds.width == 0 &&
              CCTextLayoutKey.defaultValue.isEmpty, "text", "plain text, no synthetic layout", "runs=\(run.count)")
    let stamp = CCTimeDataSource<Date>.currentDate
    let format = Date.FormatStyle().year()
    let date = Text(stamp, format: format)
    log.check(date == Text(verbatim: format.format(stamp.value)), "date", "snapshot formatted", "year")

    let marked = text.accessibilityLabel(Text(verbatim: "ClaudeLabel"))
        .accessibilityHint(Text(verbatim: "ClaudeHint"), isEnabled: true)
        .accessibilityLabel(Text(verbatim: "ClaudeDisabled"), isEnabled: false)
        .accessibilityIdentifier("ClaudeControl", isEnabled: true)
    var description = ""
    dump(marked, to: &description, maxDepth: 32, maxItems: 3000)
    log.check(["ClaudeLabel", "ClaudeHint", "ClaudeControl"].allSatisfy { description.contains($0) } &&
              !description.contains("ClaudeDisabled"), "accessibility", "only enabled modifiers",
              "marker bytes=\(description.utf8.count)")

    // Compare the outer attachment to the native no-op on the *same*
    // receiver. The negative control distinguishes hiding the whole label.
    let readable = marked.g16_accessibilityAction(.default, intent: CCOpenURLIntent())
    let named = marked.g16_accessibilityAction(
        .init(named: Text(verbatim: "CCUnavailable")), intent: CCOpenURLIntent())
    func attachment(_ modifier: AccessibilityAttachmentModifier) -> String {
        var buffer = ""
        dump(modifier, to: &buffer, maxDepth: 24, maxItems: 1000)
        return buffer.replacingOccurrences(of: "0x[0-9a-fA-F]+", with: "#", options: .regularExpression)
    }
    @MainActor func reference<V: View>(_ receiver: V, hide: Bool) -> String {
        let view = hide ? receiver.accessibilityHidden(true) : receiver.accessibilityAddTraits([])
        return attachment(view.modifier)
    }
    let actual = attachment(readable.modifier)
    let empty = reference(marked, hide: false)
    let hidden = reference(marked, hide: true)
    var preserved = ""
    dump(named, to: &preserved, maxDepth: 32, maxItems: 3000)
    let kept = ["ClaudeLabel", "ClaudeHint", "ClaudeControl"].allSatisfy { preserved.contains($0) }
    log.check(actual == empty && attachment(named.modifier) == empty &&
              actual != hidden && kept && !preserved.contains("CCUnavailable"),
              "intent.readable", "native empty attachment and readable content",
              "empty=\(actual == empty) hidden=\(actual == hidden) kept=\(kept)")

    let field = TextField(text: Binding.constant(""), selection: Binding<CCTextSelection?>.constant(nil),
                          prompt: Text("Prompt"), axis: .horizontal, label: { Text("Label") })
    let choice = Picker(selection: Binding.constant(1), content: { Text("One").tag(1) },
                        label: { Text("Choice") }, currentValueLabel: { Text("One") })
    let view = VStack {
        spacing.frame(height: 4)
        Rectangle().fill(mesh).frame(width: 64, height: 64)
        field
        choice
        readable
        date
        ControlGroup { Button("A") {}; Button("B") {} }
            .controlGroupStyle(CCPaletteControlGroupStyle())
    }
    .simultaneousGesture(TapGesture(), name: "test", isEnabled: false)
    .buttonRepeatBehavior(CCButtonRepeatBehavior.disabled)
    .fileImporter(isPresented: .constant(false), allowedContentTypes: [.text],
                  allowsMultipleSelection: false, onCompletion: { _ in }, onCancellation: {})
    guard let window = log.host(view) else { return }
    window.layoutIfNeeded()
    let size = window.rootViewController?.view.sizeThatFits(window.bounds.size) ?? .zero
    log.check(size.width > 0 && size.height > 0, "host", "nonempty mounted controls", "\(size)")
    log.done()
}
#endif
