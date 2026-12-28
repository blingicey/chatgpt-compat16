#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// A LazyHStack consults the page's ideal width during its very first
// measurement. The parent is proposed that width before a horizontal
// ScrollView replaces it with nil. Only retain it within this one pager.
private final class CCTrialProposal {
    var width: CGFloat?
    func offer(_ value: CGFloat?) {
        if let value, value.isFinite, value > 0 { width = value }
    }
}
private struct CCTrialProposalKey: EnvironmentKey {
    static var defaultValue: CCTrialProposal? { nil }
}
private extension EnvironmentValues {
    var ccTrialProposal: CCTrialProposal? {
        get { self[CCTrialProposalKey.self] }
        set { self[CCTrialProposalKey.self] = newValue }
    }
}

private struct CCTrialMeasurePager: Layout {
    let hint: CCTrialProposal
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        hint.offer(proposal.width)
        return subviews[0].sizeThatFits(proposal)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        hint.offer(bounds.width)
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
    }
    func spacing(subviews: Subviews, cache: inout ()) -> ViewSpacing { subviews[0].spacing }
}
private struct CCTrialMeasurePage: Layout {
    let hint: CCTrialProposal
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let width = hint.width else { return subviews[0].sizeThatFits(proposal) }
        let measured = subviews[0].sizeThatFits(.init(width: width, height: proposal.height))
        return CGSize(width: width, height: measured.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                          proposal: .init(width: bounds.width, height: proposal.height))
    }
    func spacing(subviews: Subviews, cache: inout ()) -> ViewSpacing { subviews[0].spacing }
}

private struct CCTrialItem: View {
    let key: Int
    @Environment(\.ccTrialProposal) private var hint
    var body: some View {
        let tile = Color.teal.frame(height: 24).background(CCWindowMark(key))
        if let hint, key < 10 {
            CCTrialMeasurePage(hint: hint) { tile }
        } else if key < 20 {
            tile.frame(width: hint?.width)
        } else {
            tile.frame(width: 254)
        }
    }
}
private struct CCTrialStrip: View {
    let start: Int
    @State private var hint = CCTrialProposal()
    private var strip: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { i in CCTrialItem(key: start+i) }
            }.scrollTargetLayout()
        }
    }
    var body: some View {
        if start < 20 {
            CCTrialMeasurePager(hint: hint) { strip.environment(\.ccTrialProposal, hint) }
        } else {
            strip
        }
    }
}
private struct CCTrialPages: View {
    var body: some View {
        VStack(spacing: 12) {
            CCTrialStrip(start: 0).frame(width: 254, height: 48)
            CCTrialStrip(start: 10).frame(width: 254, height: 48)
            CCTrialStrip(start: 20).frame(width: 254, height: 48)
        }
    }
}
@MainActor @_cdecl("cc_selftest_layoutprobe")
public func cc_selftest_layoutprobe() {
    let log = CCRoundLog("layoutprobe", afterHost: true, timeout: 25)
    _ = log.host(CCTrialPages(), staged: true) { w in
        @MainActor func inspect(_ page: Int) -> [UIScrollView] {
            let marks = CCWindowBox.all(w)
            log.trace("mounted keys=\(marks.keys.sorted())")
            for k in [page,10+page] {
                let m = marks[k], ref = marks[20+page]
                ccCompareWindow(log, "read.\(k)", m?.rect, ref?.rect, dy: k < 10 ? -120 : -60)
                log.check(m?.first?.width == 254, "initial.\(k)", "254", "\(m?.first?.width ?? -1)")
            }
            return [page,10+page,20+page].compactMap { marks[$0]?.scroll }
        }
        log.afterInitialLayout(in: w) {
            for port in inspect(0) {
                port.setContentOffset(CGPoint(x: 1016, y: 0), animated: false)
            }
            log.afterInitialLayout(in: w) {
                _ = inspect(4)
                log.done()
            }
        }
    }
}
#endif
