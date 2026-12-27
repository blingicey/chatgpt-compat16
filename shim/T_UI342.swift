#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import WidgetKit

private enum CCWidgetFixtureError: Error { case expected }

@MainActor @_cdecl("cc_selftest_ui342")
public func cc_selftest_ui342() {
    let log = CCRoundLog("ui342")
    let here = dlopen(nil, RTLD_LAZY)
    for key in ["AVURLAssetOverrideMIMETypeKey", "kCGImageAuxiliaryDataInfoColorSpace",
                "kCGImageAuxiliaryDataTypeISOGainMap"] {
        let storage = here.flatMap { dlsym($0, key) }
        let value = storage?.load(as: Optional<UnsafeRawPointer>.self) ?? nil
        log.check(value != nil, key, "non-null string storage", "present=\(value != nil)")
    }
    let trait = here.flatMap { dlsym($0, "UIAccessibilityTraitToggleButton") }?.load(as: UInt64.self)
    log.check(trait == UIAccessibilityTraits.button.rawValue, "toggle", "button bit", "\(trait ?? 0)")
    if let here { dlclose(here) }
    let first = CCSection(header: Text("H")) { Text("1"); Text("2") }
    let second = CCSection(header: Text("J")) { Text("3") }
    let sections = TupleView((first, second))
    let rows = CCSectionCollection(items: ccStaticSections(sections))
    let counts = rows.map { $0.content.count }
    log.check(counts == [2, 1] && Set(rows.map(\.id)).count == 2,
              "sections", "two stable sections", "\(counts)")
    let mixed = CCSectionCollection(items: ccStaticSections(TupleView((first, Text("3")))))
    log.check(mixed.count == 1 && mixed[0].content.count == 1, "mixed", "intact subtree", "\(mixed.count)")
    let group = Group(sections: sections) { (items: CCSectionCollection) in
        ForEach(items) { item in item.content }
    }
    let bounds = CGRect(x: 5, y: 10, width: 100, height: 80)
    let rect = Rectangle().size(width: 30, height: 10, anchor: .bottomTrailing).path(in: bounds).boundingRect
    log.check(rect == CGRect(x: 75, y: 80, width: 30, height: 10), "anchor", "bottom trailing", "\(rect)")
    let curve = CCUnitCurve.easeInOut, h = 0.00001
    let slope = (curve.value(at: 0.5 + h) - curve.value(at: 0.5 - h)) / (2 * h)
    log.check(abs(slope - curve.velocity(at: 0.5)) < 0.00001 && CCUnitCurve.linear.velocity(at: 0) == 1 &&
              CCUnitCurve.easeOut.velocity(at: 1) == 0, "velocity", "analytic matches finite difference", "\(slope)")
    let spring = CCSpring(mass: 1, stiffness: 25, damping: 20)
    log.check(spring.damping == 10 && spring.stiffness == 25, "spring", "critical cap", "\(spring.damping)")
    let str = "abc"
    log.check(CCTextSelection(insertionPoint: str.startIndex).isInsertion &&
              !CCTextSelection(range: str.startIndex..<str.endIndex).isInsertion,
              "insertion", "collapsed selection only", "compared both")
    let run = CCTextLayout.Run()
    let slice: CCTextLayout.RunSlice = run[0..<0]
    let layout = CCTextLayout(lines: [.init(runs: [run])])
    log.check(slice.isEmpty && !layout.isTruncated && layout.first?.count == 1 &&
              CCTextLayoutKey.defaultValue.isEmpty, "text", "no custom glyphs", "\(layout.count)")
    let label = Text("example").accessibilityLabel(Text("label"))
    let hint: ModifiedContent<Text, AccessibilityAttachmentModifier> =
        label.accessibilityHint(String("conditional"), isEnabled: true)
    let host = UIHostingController(rootView: VStack { group; hint })
    host.view.frame = bounds
    host.view.layoutIfNeeded()
    log.check(!host.view.bounds.isEmpty, "host", "group mounts", "\(host.view.bounds)")
    Task { @MainActor in
        do {
            let configurations = try await ccConfigurations { callback in callback(.success([])) }
            let controls = try await CCControlCenter.shared.currentControls()
            log.check(configurations.isEmpty && controls.isEmpty, "widgets", "empty results", "\(controls.count)")
        } catch { log.check(false, "widgets", "success", "error") }
        do {
            _ = try await ccConfigurations { callback in callback(.failure(CCWidgetFixtureError.expected)) }
            log.check(false, "widgetError", "propagated", "dropped")
        } catch { log.check(error is CCWidgetFixtureError, "widgetError", "propagated", "\(type(of: error))") }
        log.done()
    }
}
#endif
