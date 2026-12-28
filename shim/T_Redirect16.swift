#if targetEnvironment(simulator)
import Foundation
import Observation
import SwiftUI
import UIKit

// The functions of Redirect16.swift and the fixes that need no touch: StaticArrays16.c, WeakReferences16.c, TaskLocals16.c,
// Touch16.m (pictures) and Color.resolve. The cases for setAttributes and static arrays follow Encore-Lite's
// tests/mobile/SetAttributes.swift and tests/runtime/StaticArrays.swift at 45d16b3 (GPL-3.0).
@_silgen_name("cc16_test_empty_class") private func ccEmptyClass(_ word: UnsafeMutablePointer<UInt64>)
@_silgen_name("cc16_test_retype") private func ccRetype(_ words: UnsafeMutablePointer<UInt64>, _ count: Int)
@_silgen_name("cc16_test_weak") private func ccWeakTest() -> Int32
@_silgen_name("cc16_test_asset") private func ccAssetTest(_ image: UnsafeRawPointer) -> Int32

// MARK: setAttributes

private func ccAttributeCase(_ text: String, _ piece: Range<Int>) -> Bool {
    var old = AttributeContainer(); old.languageIdentifier = "de"; old.link = URL(string: "https://example.invalid")
    var new = AttributeContainer(); new.languageIdentifier = "fr"
    var string = AttributedString(text, attributes: old)
    let at = { (n: Int) in string.index(string.startIndex, offsetByCharacters: n) }
    let range = at(piece.lowerBound)..<at(piece.upperBound)
    string[range].cc16SetAttributes(new)
    guard String(string.characters) == text else { return false }
    for (n, index) in string.characters.indices.enumerated() {
        let run = string[index..<string.characters.index(after: index)], inside = piece.contains(n)
        guard run.languageIdentifier == (inside ? "fr" : "de"), (run.link == nil) == inside else { return false }
    }
    return true
}

// MARK: static arrays

// A static array as a compiler emits it and tools/patch_bin.py binds it.
private func ccStatic<T>(_ values: [T], pad: UInt64 = 0) -> (words: UnsafeMutablePointer<UInt64>, count: Int) {
    let bytes = values.count * MemoryLayout<T>.stride, words = 4 + (bytes + 7) / 8 + 1
    let p = UnsafeMutableRawPointer.allocate(byteCount: words * 8, alignment: 16).bindMemory(to: UInt64.self, capacity: words)
    p.initialize(repeating: 0, count: words)
    ccEmptyClass(p)
    p[1] = 0x80000004_ffffffff; p[2] = UInt64(values.count); p[3] = UInt64(values.count) << 1
    values.withUnsafeBytes { UnsafeMutableRawPointer(p + 4).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    p[words - 1] = pad
    return (p, words)
}
private func ccWalk(_ array: NSArray) -> Int { var n = 0; for _ in array { n += 1 }; return n }

// MARK: task values

private enum CCTaskValue16 {
    @TaskLocal static var text = "none"
    @TaskLocal static var big = [0]
}
private final class CCHeld16: @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var alive = 0
    static var count: Int { lock.withLock { alive } }
    init() { Self.lock.withLock { Self.alive += 1 } }
    deinit { Self.lock.withLock { Self.alive -= 1 } }
}
private enum CCTaskObject16 { @TaskLocal static var held: CCHeld16? }
// How many objects are there while the tasks run, after an inner group, and after the outer one.
private func ccTaskObjects(throwing: Bool) async -> [Int] {
    struct Stop: Error {}
    var counts: [Int] = []
    func add(_ body: () -> Void) {
        CCTaskObject16.$held.cc16WithValue(CCHeld16(), operation: body, file: #fileID, line: #line)
    }
    let seen: Int = (try? await withThrowingTaskGroup(of: Int.self, returning: Int.self, isolation: nil) { group -> Int in
        for _ in 0..<10 { add { group.addTask { try? await Task.sleep(nanoseconds: 80_000_000); return CCTaskObject16.held == nil ? 0 : 1 } } }
        await withTaskGroup(of: Void.self, returning: Void.self, isolation: nil) { inner in
            for _ in 0..<5 { add { inner.addTask { _ = CCTaskObject16.held } } }
        }
        counts.append(CCHeld16.count)
        if throwing { throw Stop() }
        var sum = 0
        for try await one in group { sum += one }
        return sum
    }) ?? -1
    return counts + [seen, CCHeld16.count]
}
private func ccReadLater() async -> String {
    try? await Task.sleep(nanoseconds: 60_000_000)
    return CCTaskValue16.text + "/\(CCTaskValue16.big.count)"
}
private func ccTaskValues() async -> [String] {
    await _Concurrency.withTaskGroup(of: String.self) { group -> [String] in
        for i in 0..<20 {
            CCTaskValue16.$text.cc16WithValue("value-\(i)-long-enough-for-the-heap", operation: {
                CCTaskValue16.$big.cc16WithValue(Array(repeating: i, count: i + 1), operation: {
                    group.addTask { await ccReadLater() }
                }, file: #fileID, line: #line)
            }, file: #fileID, line: #line)
        }
        // The memory of a value that was freed would be used again here.
        for i in 0..<50 { _ = CCTaskValue16.$text.cc16WithValue("other-\(i)-long-enough-for-the-heap", operation: { CCTaskValue16.text.count }, file: #fileID, line: #line) }
        let inner = await CCTaskValue16.$text.withValue("async", operation: { await ccReadLater() }, isolation: nil, file: #fileID, line: #line)
        var all = [inner, CCTaskValue16.text]
        for await one in group { all.append(one) }
        return all
    }
}

// MARK: a path in a model

@available(iOS 17.0, *)
private final class CCPathModel16: Observable {
    let reg = ObservationRegistrar()
    private var _path: [Int] = []
    var path: [Int] {
        get { reg.access(self, keyPath: \.path); return _path }
        set { reg.withMutation(of: self, keyPath: \.path) { _path = newValue } }
    }
}
@available(iOS 17.0, *)
private struct CCPathPage16: View {
    @State var router: CCPathModel16
    let ours: Bool
    var body: some View {
        NavigationStack(path: ours ? $router.cc16Member(\.path) : $router.path) {
            Text("Root").navigationDestination(for: Int.self) { Text("Page \($0)") }
        }
    }
}
@MainActor private func ccNavigation(_ controller: UIViewController?) -> UINavigationController? {
    guard let controller else { return nil }
    if let found = controller as? UINavigationController { return found }
    for child in controller.children { if let found = ccNavigation(child) { return found } }
    return nil
}

// MARK: pictures and colors

@MainActor private func ccInk(_ image: Image) -> Int {
    guard let cg = ImageRenderer(content: image.foregroundColor(.black).frame(width: 40, height: 40)).cgImage,
          let context = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 160, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data else { return -1 }
    context.draw(cg, in: CGRect(x: 0, y: 0, width: 40, height: 40))
    let p = data.assumingMemoryBound(to: UInt8.self)
    return (0..<1600).filter { p[$0 * 4 + 3] > 60 }.count
}
private func ccPlainResolve(_ color: Color, _ style: UIUserInterfaceStyle) -> CGFloat {
    var w: CGFloat = -1, a: CGFloat = 0
    UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getWhite(&w, alpha: &a)
    return w
}
private let ccAskColors: [(String, Color)] = [
    ("primary", .primary), ("label", Color(uiColor: .label)), ("faded", .primary.opacity(0.9)), ("red", .red),
    ("made", Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .white : .black })), ("nested", Color(uiColor: UIColor(Color.primary)))]
private func ccAsk(_ color: Color, _ scheme: ColorScheme) -> CCColorResolved {
    var values = EnvironmentValues(); values.colorScheme = scheme
    return color.resolve(in: values)
}
private func ccWrapped(_ traits: UITraitCollection = .current) -> String {
    guard traits.responds(to: NSSelectorFromString("_environmentWrapper")) else { return "unknown" }
    return traits.value(forKey: "_environmentWrapper").map { String(describing: type(of: $0)) } ?? "nil"
}
@MainActor private var ccInBody: [String] = []
private struct CCSchemeText16: View {        // an update in this environment, which the lookup remembers
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let d = ccAsk(.primary, .dark), l = ccAsk(.primary, .light)
        ccInBody.append("\(scheme) wrapper=\(ccWrapped()) dark=\(d.green) light=\(l.green) alone=\(ccPlainResolve(.primary, .dark))")
        return Text("scheme").foregroundColor(Color(d))
    }
}

// MARK: symbols on screen: the first row as this library asks for them, the second as iOS 16 does by itself

private let ccSymbols16 = ["mic", "document", "microphone.fill", "receipt", "arrow.trianglehead.clockwise"]
private struct CCSymbolPage16: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) { ForEach(ccSymbols16, id: \.self) { Image(cc16SystemName: $0).frame(width: 60, height: 60) } }
            HStack(spacing: 0) { ForEach(ccSymbols16, id: \.self) { Image(systemName: $0).frame(width: 60, height: 60) } }
        }
        .foregroundColor(.black).background(Color.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).ignoresSafeArea()
    }
}
@MainActor private func ccSymbolInk(_ view: UIView) -> [[Int]] {
    let size = CGSize(width: 60 * ccSymbols16.count, height: 120), format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in view.drawHierarchy(in: view.bounds, afterScreenUpdates: true) }
    let w = Int(size.width), h = Int(size.height)
    guard let cg = image.cgImage, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data else { return [] }
    context.draw(cg, in: CGRect(origin: .zero, size: size))
    let p = data.assumingMemoryBound(to: UInt8.self)
    return (0..<2).map { row in ccSymbols16.indices.map { column in
        var ink = 0
        for y in row * 60..<row * 60 + 60 { for x in column * 60..<column * 60 + 60 where p[(y * w + x) * 4 + 1] < 128 { ink += 1 } }
        return ink
    } }
}

@available(iOS 17.0, *)
@MainActor @_cdecl("cc_selftest_redirect16")
public func cc_selftest_redirect16() {
    let log = CCRoundLog("redirect16", afterHost: true, timeout: 40)

    let texts = ["\n", "\nabc", "\n\n", "abc\n", "abc", "\n\nabc", "a\nb"]
    var cases = 0, wrong: [String] = []
    for text in texts {
        for a in 0..<text.count { for b in (a + 1)...text.count {
            cases += 1
            if !ccAttributeCase(text, a..<b) { wrong.append("\(text.debugDescription) \(a)..<\(b)") }
        } }
    }
    log.check(wrong.isEmpty, "attributes", "every range", "cases=\(cases) wrong=\(wrong)")

    let words = ["north", "south", "east", "west"]
    let made0 = UnsafeRawPointer(ccStatic([1]).words)
    for (name, make, expect) in [
        ("string", { ccStatic(words) }, { ($0 as NSArray).isEqual(to: words) }),
        ("long", { ccStatic(["a text that does not fit into sixteen bytes", "another text that does not fit either"]) }, { ($0 as NSArray).count == 2 }),
    ] as [(String, () -> (words: UnsafeMutablePointer<UInt64>, count: Int), ([String]) -> Bool)] {
        let made = make()
        let array = unsafeBitCast(UnsafeRawPointer(made.words), to: [String].self)
        let before = ccWalk(array as NSArray)
        ccRetype(made.words, made.count - 1)            // no padding behind strings
        let again = unsafeBitCast(UnsafeRawPointer(made.words), to: [String].self), bridged = again as NSArray
        let json = (try? JSONSerialization.data(withJSONObject: bridged)).map { $0.count } ?? 0
        log.check(ccWalk(bridged) == again.count && expect(again) && bridged[1] as? String == again[1] && json > 10,
                  "static.\(name)", "\(again.count) elements in the NSArray", "before=\(before) after=\(ccWalk(bridged)) json=\(json)")
    }
    do {
        let made = ccStatic([2, 3, 5, 7, 11]); ccRetype(made.words, made.count)
        let bridged = unsafeBitCast(UnsafeRawPointer(made.words), to: [Int].self) as NSArray
        log.check(ccWalk(bridged) == 5 && bridged[4] as? Int == 11, "static.int", "5 numbers", "walked=\(ccWalk(bridged))")
        let reals = ccStatic([0.25, 0.5, 1.0]); ccRetype(reals.words, reals.count)
        let doubles = unsafeBitCast(UnsafeRawPointer(reals.words), to: [Double].self) as NSArray
        log.check(ccWalk(doubles) == 3 && doubles[1] as? Double == 0.5, "static.double", "3 numbers", "walked=\(ccWalk(doubles))")
        let flat = ccStatic([Float(0.5), 1, 2], pad: 0x1_0000_4000)      // an address in an app
        ccRetype(flat.words, flat.count)
        let floats = unsafeBitCast(UnsafeRawPointer(flat.words), to: [Float].self) as NSArray
        log.check(ccWalk(floats) == 3 && floats[2] as? Float == 2, "static.float", "3 numbers", "walked=\(ccWalk(floats))")
    }
    // What only looks like one of these stays as it was: an array of smaller numbers, of addresses, of pairs of strings.
    func untouched(_ made: (words: UnsafeMutablePointer<UInt64>, count: Int)) -> Bool {
        let was = made.words[0]
        // Another array follows, as it does in an app.
        let both = UnsafeMutablePointer<UInt64>.allocate(capacity: made.count - 1 + 5)
        both.update(from: made.words, count: made.count - 1)
        let last = ccStatic([7]); (both + made.count - 1).update(from: last.words, count: 5)
        ccRetype(both, made.count - 1 + 5)
        return both[0] == was && both[made.count - 1] != was
    }
    let odd = [("int32", untouched(ccStatic([Int32(1), 2]))), ("bytes", untouched(ccStatic([UInt8(0), 1, 2]))),
               ("address", untouched(ccStatic([UInt(bitPattern: made0), UInt(bitPattern: made0)]))),
               ("pairs", untouched(ccStatic([("a", "b"), ("c", "d")]))), ("points", untouched(ccStatic([CGPoint(x: 1, y: 2), CGPoint(x: 3, y: 4)])))]
    log.check(odd.allSatisfy { $0.1 }, "static.others", "left alone", "\(odd)")
    let weak = ccWeakTest()
    log.check(weak == 0, "weak", "nil for an object that goes away", "result=\(weak)")

    let small = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
    let wide = UIImage(cgImage: small.cgImage!, scale: 0.5, orientation: .up)
    let asset = withExtendedLifetime(wide) { ccAssetTest(Unmanaged.passUnretained(wide).toOpaque()) }
    log.check(asset & 2 == 0, "asset", "no exception for a scale below 1", "iOS 16 alone raises=\(asset & 1) with the library raises=\(asset >> 1)")
    log.check(ccInk(Image(uiImage: wide)) > 0, "asset.draw", "drawn by SwiftUI", "ink=\(ccInk(Image(uiImage: wide)))")

    let ours = CCPathModel16(), alone = CCPathModel16()
    let page = ZStack {
        HStack { CCPathPage16(router: ours, ours: true); CCPathPage16(router: alone, ours: false) }
        HStack { CCSchemeText16().environment(\.colorScheme, .light); CCSchemeText16().environment(\.colorScheme, .dark) }
        CCSymbolPage16()
    }
    guard let window = log.host(page) else { return }
    let wait = { (seconds: Double) in try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
    Task { @MainActor in
        let values = await ccTaskValues()
        let expected = Set((0..<20).map { "value-\($0)-long-enough-for-the-heap/\($0 + 1)" })
        log.check(values.count == 22 && values[0] == "async/1" && values[1] == "none" && Set(values.dropFirst(2)) == expected, "task.values",
                  "each task its own values", "count=\(values.count) first=\(values.prefix(2)) wrong=\(Set(values.dropFirst(2)).subtracting(expected).count)")
        let kept = await ccTaskObjects(throwing: false), thrown = await ccTaskObjects(throwing: true)
        log.check(kept == [15, 10, 0], "task.objects", "seen by ten tasks, then let go", "\(kept)")
        log.check(thrown == [15, -1, 0], "task.thrown", "let go after an error too", "\(thrown)")
        log.check(CCTaskValue16.text == "none", "task.after", "no value left", CCTaskValue16.text)

        await wait(0.6)
        @MainActor func depths() -> [Int] {
            func all(_ c: UIViewController) -> [Int] { (c as? UINavigationController).map { [$0.viewControllers.count] } ?? c.children.flatMap(all) }
            return window.rootViewController.map(all) ?? []
        }
        let start = depths()
        ours.path = [1]; alone.path = [1]; await wait(1.2)
        let pushed = depths()
        log.check(start == [1, 1] && pushed.first == 2, "path.push", "the new path is shown", "start=\(start) pushed=\(pushed) (ours, iOS 16 alone)")
        ours.path = [1, 2]; await wait(1.2)
        for _ in 0..<20 where depths().first != 3 { await wait(0.2) }        // a slow machine is still showing the first page
        log.check(depths().first == 3, "path.again", "a second page", "depths=\(depths())")
        ours.path = []; await wait(1.2)
        log.check(depths().first == 1, "path.pop", "back to the root", "depths=\(depths())")
        ours.path = [7]; await wait(1.2)
        ccNavigation(window.rootViewController)?.popViewController(animated: false); await wait(0.8)
        log.check(ours.path.isEmpty, "path.back", "the model hears of the back button", "path=\(ours.path)")

        for line in ccInBody { log.trace("in a body: \(line)") }
        log.trace("outside: wrapper=\(ccWrapped()) window=\(ccWrapped(window.traitCollection)) root=\(window.rootViewController.map { ccWrapped($0.view.traitCollection) } ?? "none")")
        for (name, color) in ccAskColors {
            let d = ccAsk(color, .dark), l = ccAsk(color, .light)
            log.trace("\(name) \(String(reflecting: type(of: Mirror(reflecting: color).children.first?.value ?? 0))) dark=\(d.red),\(d.green),\(d.opacity) light=\(l.red),\(l.green),\(l.opacity) alone=\(ccPlainResolve(color, .dark))")
            if name == "nested" { continue }        // a UIColor that SwiftUI made: right once an update in that scheme was seen
            log.check(name == "red" ? d.red > 0.9 && d.green > l.green : d.green > 0.6 && l.green < 0.4, "color.\(name)", "the dark one in dark mode",
                      "dark=\(d.green) light=\(l.green)")
        }
        if let view = window.rootViewController?.view {
            let ink = ccSymbolInk(view)
            log.check(ink.count == 2 && ink[0].allSatisfy { $0 > 30 } && abs(ink[0][0] - ink[1][0]) < 12, "symbols", "all drawn, a known name unchanged",
                      "\(ccSymbols16) ours=\(ink.first ?? []) alone=\(ink.last ?? [])")
        }
        log.done()
    }
}
#endif
