#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private final class CCRowScopeReport {
    var outer = [[Int]]()
    var inner = [[Int]]()
}

private struct CCAlignmentCases: View {
    let report: CCRowScopeReport
    var body: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<12, id: \.self) { _ in Color.blue.frame(width: 62) }
                }.padding(.horizontal, 8).scrollTargetLayout()
            }.frame(width: 262, height: 64)
                .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())

            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(0..<5, id: \.self) { _ in Color.blue.frame(width: 150) }
                }.scrollTargetLayout()
            }.frame(width: 262, height: 72)
                .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())

            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { row in
                        Color.blue.frame(width: row == 1 ? 480 : 160)
                    }
                }.scrollTargetLayout()
            }.frame(width: 262, height: 80)
                .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in
                        if i == 0 {
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 0) {
                                    ForEach(100..<110, id: \.self) { _ in Color.green.frame(width: 50) }
                                }.scrollTargetLayout()
                            }.frame(width: 200, height: 48)
                                .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) {
                                    report.inner.append($0)
                                }
                        } else {
                            Color.gray.frame(width: 200, height: 48)
                        }
                    }
                }.scrollTargetLayout()
            }.frame(width: 200, height: 144)
                .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) {
                    report.outer.append($0)
                }
        }
    }
}

@MainActor private func ccRowViews<T: UIView>(_ type: T.Type, in v: UIView) -> [T] {
    var views = [T]()
    if let typed = v as? T { views.append(typed) }
    for child in v.subviews { views += ccRowViews(type, in: child) }
    return views
}

// SCR-5/6/7. Like targetmotion, drive the installed phase callbacks and
// make UIKit move the real viewport. None of these placements should snap.
@MainActor @_cdecl("cc_selftest_rowalign")
public func cc_selftest_rowalign() {
    let log = CCRoundLog("rowalign", afterHost: true), report = CCRowScopeReport()
    _ = log.host(CCAlignmentCases(report: report), staged: true) { window in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
            log.afterInitialLayout(in: window) {
                let hooks = ccRowViews(CCScrollProbeView.self, in: window).map { $0.hook }
                let tests: [(String, CGFloat, CGFloat)] = [
                    ("container", 64, 130), ("end", 72, 536), ("oversized", 80, 280)
                ]
                var moving = [(String, CCScrollHook, UIScrollView, CGFloat)]()
                for (name, height, x) in tests {
                    guard let hook = hooks.first(where: { $0.scrollView?.bounds.height == height && !$0.onPhase.isEmpty }),
                          let s = hook.scrollView else {
                        log.check(false, name, "attached phase hook", "missing")
                        continue
                    }
                    let ctx = CCScrollPhaseChangeContext(_geometry: CCScrollGeometry(s), _velocity: .zero)
                    hook.onPhase.forEach { $0(.idle, .interacting, ctx) }
                    s.setContentOffset(CGPoint(x: x, y: 0), animated: false)
                    moving.append((name, hook, s, x))
                }
                let nested = ccRowViews(UIScrollView.self, in: window).first { $0.bounds.height == 48 }
                nested?.setContentOffset(CGPoint(x: 150, y: 0), animated: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    for (_, hook, s, _) in moving {
                        let ctx = CCScrollPhaseChangeContext(_geometry: CCScrollGeometry(s), _velocity: .zero)
                        hook.onPhase.forEach { $0(.interacting, .idle, ctx) }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
                        for (name, _, s, x) in moving {
                            let end = s.contentSize.width - s.bounds.width
                            log.check(abs(s.contentOffset.x - x) < 2 && end >= x - 1 && (name != "end" || abs(end - x) < 2),
                                      name, "\(x)", "x=\(s.contentOffset.x) end=\(end)")
                        }
                        log.check(report.inner.last == [103,104,105,106], "inner", "103...106", "\(report.inner)")
                        log.check(report.outer.last == [0,1,2] && report.outer.joined().allSatisfy { $0 < 100 },
                                  "outer", "0...2 only", "\(report.outer)")
                        log.done()
                    }
                }
            }
        }
    }
}

private final class CCRowIdentityReport: ObservableObject {
    @Published var position = CCScrollPosition(idType: Never.self, edge: .bottom)
    @Published var extra = CCScrollPosition(idType: Never.self)
    @Published var inner: Int?
    @Published var outer: Int?
    @Published var jump = false
    var appearances = [UUID]()
    var observed = [UUID]()
}

private struct CCStatefulRow: View {
    let appeared: (UUID) -> Void
    @State private var token = UUID()
    var body: some View {
        Color.orange.frame(height: 32).onAppear { appeared(token) }
    }
}
private final class CCHeaderMarker: UIView {}
private struct CCHeaderProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> CCHeaderMarker { CCHeaderMarker() }
    func updateUIView(_ uiView: CCHeaderMarker, context: Context) {}
}
private struct CCIdentityCases: View {
    @ObservedObject var report: CCRowIdentityReport
    private var numbered: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(0..<15, id: \.self) { i in
                    Text("Row \(i)").frame(height: 32)
                }
            }.scrollTargetLayout()
        }
    }
    var body: some View {
        VStack(spacing: 8) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<12, id: \.self) { i in
                        if i == 10 { CCStatefulRow { report.appearances.append($0) } }
                        else { Color.blue.frame(height: 32) }
                    }
                }.scrollTargetLayout()
            }.frame(width: 220, height: 80).scrollPosition($report.position)

            numbered.frame(width: 220, height: 84)
                .scrollPosition(id: $report.inner, anchor: .top)
                .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())
            numbered.frame(width: 220, height: 88)
                .scrollTargetBehavior(CCViewAlignedScrollTargetBehavior())
                .scrollPosition(id: $report.outer, anchor: .top)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<15, id: \.self) { i in
                            Text("Other \(i)").frame(height: 32)
                        }
                        Color.clear.frame(height: 32).id("bottom")
                    }.scrollTargetLayout()
                }.frame(width: 220, height: 92)
                    .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) { _ in }
                    .onChange(of: report.jump) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
            }
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    CCSection {
                        ForEach(0..<24, id: \.self) { i in Text("Item \(i)").frame(height: 32) }
                    } header: {
                        Color.yellow.frame(height: 24).background(CCHeaderProbe())
                    }
                }.scrollTargetLayout()
            }.frame(width: 220, height: 96)
                .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) { _ in }

            // A mixed stack takes the generic path. Its untagged rows exercise
            // the diagnostic repeatedly while the Int listener stays present.
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(0..<2, id: \.self) { i in
                        if i == 0 { CCStatefulRow { report.observed.append($0) } }
                        else { Color.blue.frame(height: 32) }
                    }
                    Color.gray.frame(height: 16)
                    Color.gray.frame(height: 16)
                }.scrollTargetLayout()
            }.frame(width: 220, height: 100)
                .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.5) { _ in }
                .scrollPosition($report.extra)
        }
    }
}

// Both simulator runners use a fresh installation. Check the real log sink
// for one message per type, even if an earlier test met that type first.
private func ccRowWarnings() -> [String] {
    let url = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents/GPTCompat16.log")
    guard let data = try? Data(contentsOf: url) else { return [] }
    let prefix = "scroll row has no app id (", suffix = "), jump by id unavailable"
    return String(decoding: data, as: UTF8.self).components(separatedBy: "\n").compactMap { line in
        guard let start = line.range(of: prefix)?.upperBound, line.hasSuffix(suffix) else { return nil }
        return String(line[start...].dropLast(suffix.count))
    }
}

// SCR-9/10. The tracked row remains in the viewport throughout. Change the
// registered ID type independently of the row data, and exercise both the
// shim's scroll commands and an external reader with a different ID type.
@MainActor @_cdecl("cc_selftest_rowidentity")
public func cc_selftest_rowidentity() {
    let log = CCRoundLog("rowidentity", afterHost: true), report = CCRowIdentityReport()
    let sample = ForEach(0..<2, id: \.self) { i in
        if i == 0 { CCStatefulRow { report.appearances.append($0) } }
        else { Color.blue.frame(height: 32) }
    }
    for item in Mirror(reflecting: sample).children {
        let child = Mirror(reflecting: item.value)
        let names = child.children.prefix(2).map { $0.label ?? "_" }
        log.trace("\(item.label ?? "_") \(String(describing:type(of:item.value)).prefix(80)) fields=\(names)")
    }
    _ = log.host(CCIdentityCases(report: report), staged: true) { window in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            log.afterInitialLayout(in: window) {
                let scrolls = ccRowViews(UIScrollView.self, in: window)
                guard let section = scrolls.first(where: { $0.bounds.height == 96 }) else {
                    log.check(false, "section", "present", "missing")
                    log.done()
                    return
                }
                let before = report.appearances
                let observed = report.observed
                let probes = scrolls.first { $0.bounds.height == 80 }.map { ccRowIdentityProbe($0) } ?? "missing"
                log.check(probes.hasPrefix("probes=0 "), "noListener", "zero row probes", probes)
                let hadHeader = CCRoundLog.find(CCHeaderMarker.self, in: section) != nil
                section.setContentOffset(CGPoint(x: 0, y: 192), animated: false)
                report.position.scrollTo(id: 9, anchor: .top)
                report.extra = CCScrollPosition(idType: String.self, y: 0)
                report.inner = 7
                report.outer = 8
                report.jump = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    log.afterInitialLayout(in: window) {
                        let after = report.appearances
                        if let list = scrolls.first(where: { $0.bounds.height == 80 }) {
                            log.trace(ccRowIdentityProbe(list))
                        }
                        // A Never -> Int transition installs the first listener,
                        // replacing the native stack once. A second listener on
                        // an already observed stack must preserve the row.
                        log.check(before.count == 1 && after.count == 2 && Set(after).count == 2,
                                  "state", "one remount on first typed request",
                                  "mounts=\(before.count)->\(after.count) states=\(Set(after).count)")
                        log.check(observed.count == 1 && report.observed == observed,
                                  "observed", "one mount, same state",
                                  "mounts=\(observed.count)->\(report.observed.count)")
                        let warnings = ccRowWarnings()
                        log.check(!warnings.isEmpty && Set(warnings).count == warnings.count,
                                  "noAppID", "one diagnostic per missing id type",
                                  "messages=\(warnings.count) types=\(Set(warnings).count)")
                        for (name, height, y) in [("typed", 80, 288), ("innerID", 84, 224),
                                                 ("outerID", 88, 256), ("foreign", 92, 420)] {
                            let actual = scrolls.first { $0.bounds.height == CGFloat(height) }?.contentOffset.y ?? -1
                            log.check(abs(actual - CGFloat(y)) < 2, name, "\(y)", "\(actual)")
                        }
                        let header = CCRoundLog.find(CCHeaderMarker.self, in: section)
                        let top = header.map { $0.convert($0.bounds, to: section).minY - section.bounds.minY } ?? -999
                        log.check(hadHeader && abs(top) < 2 && abs(section.contentOffset.y - 192) < 2,
                                  "pinned", "header at 0", "initial=\(hadHeader) top=\(top) y=\(section.contentOffset.y)")
                        log.done()
                    }
                }
            }
        }
    }
}
#endif
