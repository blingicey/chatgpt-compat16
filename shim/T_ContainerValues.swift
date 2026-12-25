#if targetEnvironment(simulator)
import SwiftUI

private enum CCRowTitle: CCContainerValueKey { static let defaultValue = "" }
private enum CCRowRank: CCContainerValueKey { static let defaultValue = 0 }

private extension CCContainerValues {
    var rowTitle: String {
        get { self[CCRowTitle.self] }
        set { self[CCRowTitle.self] = newValue }
    }
    var rowRank: Int {
        get { self[CCRowRank.self] }
        set { self[CCRowRank.self] = newValue }
    }
}

@MainActor @_cdecl("cc_selftest_containervalues")
public func cc_selftest_containervalues() {
    let log = CCRoundLog("containervalues")
    let first = Text("First").containerValue(\.rowTitle, "A").containerValue(\.rowRank, 17)
    let second = Text("Second").containerValue(\.rowTitle, "B")
    let plain = Text("Third")
    let single = ForEach(subviews: first) { (item: CCSubview) in item }
    let value = single.data.first?.containerValues
    log.check(value?.rowTitle == "A" && value?.rowRank == 17, "single", "A 17",
              "\(value?.rowTitle ?? "-") \(value?.rowRank ?? -1)")
    let rows = ForEach(subviews: TupleView((first, second, plain))) { (item: CCSubview) in item }
    let labels = rows.data.map { $0.containerValues.rowTitle }
    let ranks = rows.data.map { $0.containerValues.rowRank }
    log.check(labels == ["A", "B", ""], "titles", "A B default", "\(labels)")
    log.check(ranks == [17, 0, 0], "ranks", "17 0 0", "\(ranks)")

    let group = CCSection(header: Text("Header"), footer: Text("Footer")) {
        first
        second
    }.containerValue(\.rowRank, 42).containerValue(\.rowTitle, "Group")
    let other = CCSection { plain }
    let list = ForEach(sections: TupleView((group, other))) { (item: CCSectionConfiguration) in item.content }
    let names = list.data.map { $0.containerValues.rowTitle }
    let numbers = list.data.map { $0.containerValues.rowRank }
    log.check(names == ["Group", ""] && numbers == [42, 0],
              "section", "Group 42, default", "\(names) \(numbers)")
    let section = list.data.first
    let nested = section?.content.map { $0.containerValues.rowTitle } ?? []
    log.check(nested == ["A", "B"] && section?.header.count == 1 && section?.footer.count == 1,
              "children", "independent titles and both boundaries", "\(nested)")
    log.check(section?.header.first?.containerValues.rowRank == 0 &&
              section?.footer.first?.containerValues.rowRank == 0,
              "scope", "no leakage into header or footer", "\(numbers)")
    log.done()
}
#endif
