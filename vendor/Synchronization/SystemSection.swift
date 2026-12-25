import SwiftUI

// The system's Section, built here on behalf of libGPTCompat16. That library exports its stand-in
// under the system type's symbol names, so any use of SwiftUI.Section inside it would resolve to the
// stand-in itself. This library has no such names and reaches the real type.
@_silgen_name("cc_real_section")
public func ccRealSection<P: View, C: View, F: View>(header: P, footer: F, content: C) -> AnyView {
    AnyView(Section(header: header, footer: footer) { content })
}

@_silgen_name("cc_real_section_size")
public func ccRealSectionSize() -> Int {
    MemoryLayout<Section<Text, Text, EmptyView>>.size
}
