import SwiftUI

// Stand-in for SwiftUI.Section as the app sees it. Code built with the iOS 26 SDK bit-casts the tuple
// (header, content, footer, Binding<Bool>?) to Section; the iOS 16 type is smaller, so the cast traps.
// The app's Section descriptor, metadata accessor, View conformance and init(header:content:) are
// rebound to this type (data/genuine_*.tsv). Field order and types must stay exactly as below.
public struct CCSection<Parent, Content, Footer> {
    var header: Parent
    var content: Content
    var footer: Footer
    var isExpanded: Binding<Bool>?   // iOS 17 API; ignored here, the section is always expanded
}

private enum CCSectionNote {
    static let once: Void = {
        let a = MemoryLayout<CCSection<Bool, Int64, Bool>>.size
        let b = MemoryLayout<(Bool, Int64, Bool, Binding<Bool>?)>.size
        let s = MemoryLayout<Section<Text, Text, EmptyView>>.size
        let m = MemoryLayout<CCSection<Text, Text, EmptyView>>.size
        let line = "section stand-in in use: layout \(a == b ? "ok" : "MISMATCH \(a) vs \(b)"), system \(s) app \(m)"
        line.withCString { ccCompatLog($0) }
    }()
}

extension CCSection: View where Parent: View, Content: View, Footer: View {
    @MainActor @preconcurrency public var body: Section<Parent, Content, Footer> {
        _ = CCSectionNote.once
        // header:footer:content: is a real exported entry point since iOS 13. Do not switch to the
        // closure-label initialisers: newer SDKs inline them into the same bit-cast.
        return Section(header: header, footer: footer) { content }
    }
}

extension CCSection where Parent: View, Content: View, Footer == EmptyView {
    public init(header: Parent, @ViewBuilder content: () -> Content) {
        self.init(header: header, content: content(), footer: EmptyView(), isExpanded: nil)
    }
}

// For the self-test in T_ContainerRows.swift.
func ccSectionLayoutSizes() -> (standIn: Int, tuple: Int, system: Int) {
    (MemoryLayout<CCSection<Text, Text, EmptyView>>.size,
     MemoryLayout<(Text, Text, EmptyView, Binding<Bool>?)>.size,
     MemoryLayout<Section<Text, Text, EmptyView>>.size)
}
