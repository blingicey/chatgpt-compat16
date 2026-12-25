#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// The app names the result type of Tab._identifiedView through the symbol of its opaque type descriptor
// (the tuple of two tabs in a TabView builder is laid out from it), while the values themselves come from
// the stand-in's _identifiedView. Both must be the same type: the symbol under SwiftUI's name has to be the
// stand-in's own descriptor, exported by this library, and has to resolve to the type the getter returns.

@_silgen_name("cc_test_opaque_metadata")
private func ccTestOpaqueMetadata(_ arguments: UnsafeRawPointer, _ descriptor: UnsafeRawPointer) -> UnsafeRawPointer?

private final class CCTabDescriptorState: ObservableObject {
    @Published var selection = 1
    @Published var shown = true
}
private final class CCTabDescriptorPage: UILabel {}
private struct CCTabDescriptorLabel: UIViewRepresentable {
    let text: String
    func makeUIView(context: Context) -> CCTabDescriptorPage { CCTabDescriptorPage() }
    func updateUIView(_ label: CCTabDescriptorPage, context: Context) { label.text = text }
}
private struct CCTabDescriptorView: View {
    @ObservedObject var state: CCTabDescriptorState
    var body: some View {
        if state.shown {
            // The shape of the app's two-tab screens: a tuple of two _identifiedView results.
            TabView(selection: $state.selection) {
                CCTabContentBuilder<Int>.Content(content: CCTabContentBuilder<Int>.buildBlock(
                    CCTab(value: 1, content: { CCTabDescriptorLabel(text: "one") }, label: { Text("One") }),
                    CCTab(value: 2, content: { CCTabDescriptorLabel(text: "two") }, label: { Text("Two") })))
            }
        } else {
            Text("closed")
        }
    }
}

@MainActor @_cdecl("cc_selftest_tabdescriptor")
public func cc_selftest_tabdescriptor() {
    let log = CCRoundLog("tabdescriptor")
    let system = "$s7SwiftUI3TabVAASHRzAA4ViewR_AaDR0_rlE011_identifiedD0QrvpQOMQ"
    let own = "$s11GPTCompat165CCTabVAASHRz7SwiftUI4ViewR_AdER0_rlE011_identifiedE0QrvpQOMQ"
    // This library's own image: a lookup through its handle starts with its own exports.
    var info = Dl_info()
    var handle: UnsafeMutableRawPointer?
    if let here = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "cc_selftest_tabdescriptor"), dladdr(here, &info) != 0,
       let path = info.dli_fname {
        handle = dlopen(path, RTLD_NOW | RTLD_NOLOAD)
    }
    let alias = handle.flatMap { dlsym($0, system) }, mine = handle.flatMap { dlsym($0, own) }
    var where_ = "none"
    if let alias, dladdr(alias, &info) != 0, let path = info.dli_fname {
        where_ = String(cString: path).split(separator: "/").last.map(String.init) ?? "?"
    }
    let other = dlsym(UnsafeMutableRawPointer(bitPattern: -2), system)
    log.check(alias != nil && alias == mine && where_.contains("libGPTCompat16"), "alias",
              "SwiftUI's name is this library's descriptor",
              "found=\(alias != nil) same=\(alias == mine) image=\(where_) default_lookup_same=\(other == alias)")

    let tab = CCTab(value: 1, content: { Text("a") }, label: { Text("b") })
    let expected = unsafeBitCast(type(of: tab._identifiedView) as Any.Type, to: UnsafeRawPointer.self)
    var resolved: UnsafeRawPointer?
    if let alias {
        let hashable: any Hashable.Type = Int.self, view: any View.Type = Text.self
        let arguments: [UnsafeRawPointer] = [
            unsafeBitCast(Int.self as Any.Type, to: UnsafeRawPointer.self),
            unsafeBitCast(Text.self as Any.Type, to: UnsafeRawPointer.self),
            unsafeBitCast(Text.self as Any.Type, to: UnsafeRawPointer.self),
            unsafeBitCast(hashable, to: (UnsafeRawPointer, UnsafeRawPointer).self).1,
            unsafeBitCast(view, to: (UnsafeRawPointer, UnsafeRawPointer).self).1,
            unsafeBitCast(view, to: (UnsafeRawPointer, UnsafeRawPointer).self).1,
        ]
        resolved = arguments.withUnsafeBufferPointer { ccTestOpaqueMetadata(UnsafeRawPointer($0.baseAddress!), UnsafeRawPointer(alias)) }
    }
    log.check(resolved != nil && resolved == expected, "resolve", "the descriptor gives the type the getter returns",
              "resolved=\(resolved != nil) same=\(resolved == expected) type=\(String(reflecting: type(of: tab._identifiedView)).prefix(120))")

    let state = CCTabDescriptorState()
    guard let w = log.host(CCTabDescriptorView(state: state)) else { return }
    func after(_ seconds: Double, _ action: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: action)
    }
    func shown() -> String {
        let bar = CCRoundLog.find(UITabBar.self, in: w)
        let items = bar?.items ?? []
        let selected = bar?.selectedItem.flatMap { items.firstIndex(of: $0) } ?? -1
        return "items=\(items.count) index=\(selected) page=\(CCRoundLog.find(CCTabDescriptorPage.self, in: w)?.text ?? "none")"
    }
    after(0.9) {
        log.check(shown() == "items=2 index=0 page=one", "mount", "two tabs, the first selected", shown())
        state.selection = 2
        after(0.9) {
            log.check(shown() == "items=2 index=1 page=two", "switch", "the second tab selected", shown())
            state.shown = false
            after(0.9) {
                log.check(CCRoundLog.find(UITabBar.self, in: w) == nil, "teardown", "the tab view is gone",
                          "tabbar=\(CCRoundLog.find(UITabBar.self, in: w) != nil)")
                log.done()
            }
        }
    }
}
#endif
