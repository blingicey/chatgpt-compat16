#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCContainerLabel: UILabel {}

private struct CCContainerMarker: UIViewRepresentable {
    let name: String
    init(_ name: String) { self.name = name }
    func makeUIView(context: Context) -> CCContainerLabel { CCContainerLabel() }
    func updateUIView(_ view: CCContainerLabel, context: Context) { view.text = name }
}

@MainActor @_cdecl("cc_selftest_containerrows")
public func cc_selftest_containerrows() {
    let log = CCRoundLog("containerrows", afterHost: true)
    let tuple = TupleView((CCContainerMarker("A"), EmptyView(), CCContainerMarker("B")))
    let rows = ForEach(subviews: tuple) { (row: CCSubview) in
        VStack(spacing: 0) {
            CCContainerMarker("slot")
            row
        }
    }
    let again = ForEach(subviews: tuple) { (row: CCSubview) in row }
    let ids = rows.data.map(\.id)
    log.check(ids.count == 2 && Set(ids).count == 2 && ids == again.data.map(\.id),
              "rowIDs", "two distinct, stable IDs", "count=\(ids.count) unique=\(Set(ids).count)")
    let single = CCContainerMarker("single")
    let one = ForEach(subviews: single) { (row: CCSubview) in row }
    log.check(one.data.count == 1 && one.data.first?.id == ccWhole(single).id,
              "single", "original one-row identity", "count=\(one.data.count)")

    let first = CCSection(header: CCContainerMarker("H1"), footer: CCContainerMarker("F1")) {
        CCContainerMarker("C1")
        CCContainerMarker("C2")
    }
    let second = CCSection(header: CCContainerMarker("H2")) { CCContainerMarker("C3") }
    let dynamic = ForEach([1, 2], id: \.self) { i in CCContainerMarker(String(i)) }
    let mixed = TupleView((single, dynamic))
    let opaque = ForEach(subviews: mixed) { (row: CCSubview) in row }
    log.check(opaque.data.count == 1 && opaque.data.first?.id == ccWhole(mixed).id,
              "dynamic", "keep original subtree", "count=\(opaque.data.count)")
    let partial = TupleView((first, single))
    let fallback = ForEach(sections: partial) { (section: CCSectionConfiguration) in section.content }
    log.check(fallback.data.count == 1 && fallback.data.first?.content.first?.id == ccWhole(partial).id,
              "mixed", "no partial extraction", "count=\(fallback.data.count)")
    let sizes = ccSectionLayoutSizes()
    log.check(sizes.standIn == sizes.tuple && sizes.system != sizes.standIn,
              "sectionLayout", "stand-in equals the 4-tuple, system type differs",
              "standIn=\(sizes.standIn) tuple=\(sizes.tuple) system=\(sizes.system)")
    let cast = unsafeBitCast((CCContainerMarker("H9"), CCContainerMarker("C9"), EmptyView(), Optional<Binding<Bool>>.none),
                             to: CCSection<CCContainerMarker, CCContainerMarker, EmptyView>.self)
    let castRows = ForEach(sections: cast) { (section: CCSectionConfiguration) in section.content }
    log.check(castRows.data.map { [$0.header.count, $0.content.count, $0.footer.count] } == [[1, 1, 0]],
              "sectionCast", "one section with header and one row", "count=\(castRows.data.count)")
    let sections = ForEach(sections: TupleView((first, second))) { (section: CCSectionConfiguration) in
        VStack(spacing: 0) {
            CCContainerMarker("section")
            section.header
            section.content
            section.footer
        }
    }
    let counts = sections.data.map { [$0.header.count, $0.content.count, $0.footer.count] }
    log.check(counts == [[1,2,1],[1,1,0]] && Set(sections.data.map(\.id)).count == 2,
              "sections", "two distinct sections with headers and optional footer", "\(counts)")

    _ = log.host(VStack(spacing: 0) { rows; one; sections }, staged: true) { w in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            log.afterInitialLayout(in: w) {
                var labels: [CCContainerLabel] = []
                @MainActor func collect(_ v: UIView) {
                    if let label = v as? CCContainerLabel, !label.isHidden, !label.bounds.isEmpty {
                        labels.append(label)
                    }
                    v.subviews.forEach { collect($0) }
                }
                collect(w)
                let actual = labels.sorted {
                    $0.convert($0.bounds, to: w).minY < $1.convert($1.bounds, to: w).minY
                }.compactMap(\.text)
                let expected = ["slot","A","slot","B","single","section","H1","C1","C2","F1","section","H2","C3"]
                log.check(actual == expected, "render", "\(expected)", "\(actual)")
                log.done()
            }
        }
    }
}
#endif
