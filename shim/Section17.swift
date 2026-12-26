import SwiftUI

// Stand-in for SwiftUI.Section as the app sees it. Code built with the iOS 26 SDK bit-casts the tuple
// (header, content, footer, Binding<Bool>?) to Section; the iOS 16 type is smaller, so the cast traps.
// The app's Section descriptor, metadata accessor, View conformance and init(header:content:) are
// rebound to this type (apps/<app>/data/genuine_*.tsv). Field order and types must stay exactly as below.
//
// This library must never name SwiftUI.Section: its exported aliases carry the system type's symbol
// names, so such a reference would bind to this stand-in (tools/build.sh checks). The real Section is
// built in libswiftSynchronization (vendor/Synchronization/SystemSection.swift).
public struct CCSection<Parent, Content, Footer> {
    var header: Parent
    var content: Content
    var footer: Footer
    var isExpanded: Binding<Bool>?   // iOS 17 API; ignored here, the section is always expanded
}

@_silgen_name("cc_real_section")
private func ccRealSection<P: View, C: View, F: View>(header: P, footer: F, content: C) -> AnyView

@_silgen_name("cc_real_section_size")
func ccRealSectionSize() -> Int

private enum CCSectionNote {
    static let once: Void = {
        let a = MemoryLayout<CCSection<Bool, Int64, Bool>>.size
        let b = MemoryLayout<(Bool, Int64, Bool, Binding<Bool>?)>.size
        let m = MemoryLayout<CCSection<Text, Text, EmptyView>>.size
        let line = "section stand-in in use: layout \(a == b ? "ok" : "MISMATCH \(a) vs \(b)"), system \(ccRealSectionSize()) app \(m)"
        line.withCString { ccCompatLog($0) }
    }()
}

extension CCSection: View where Parent: View, Content: View, Footer: View {
    @MainActor @preconcurrency public var body: AnyView {
        _ = CCSectionNote.once
        return ccRealSection(header: header, footer: footer, content: content)
    }
}

extension CCSection where Parent: View, Content: View, Footer == EmptyView {
    public init(header: Parent, @ViewBuilder content: () -> Content) {
        self.init(header: header, content: content(), footer: EmptyView(), isExpanded: nil)
    }
}

// Used inside this library (self-tests) in place of the system initialisers.
extension CCSection where Parent: View, Content: View, Footer: View {
    init(header: Parent, footer: Footer, @ViewBuilder content: () -> Content) {
        self.init(header: header, content: content(), footer: footer, isExpanded: nil)
    }
}
extension CCSection where Parent: View, Content: View, Footer == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent) {
        self.init(header: header(), content: content(), footer: EmptyView(), isExpanded: nil)
    }
}
extension CCSection where Parent == EmptyView, Content: View, Footer == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(header: EmptyView(), content: content(), footer: EmptyView(), isExpanded: nil)
    }
}

// For the self-test in T_ContainerRows.swift.
func ccSectionLayoutSizes() -> (standIn: Int, tuple: Int, system: Int) {
    (MemoryLayout<CCSection<Text, Text, EmptyView>>.size,
     MemoryLayout<(Text, Text, EmptyView, Binding<Bool>?)>.size,
     ccRealSectionSize())
}
