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

private final class CCResizeModel: ObservableObject {
    @Published var width: CGFloat = 240
}
private struct CCLaneWidthKey: EnvironmentKey {
    static var defaultValue: CGFloat? { nil }
}
private extension EnvironmentValues {
    var ccLaneWidth: CGFloat? {
        get { self[CCLaneWidthKey.self] }
        set { self[CCLaneWidthKey.self] = newValue }
    }
}
private struct CCWidthFromParent: ViewModifier {
    @Environment(\.ccLaneWidth) private var width
    func body(content: Content) -> some View { content.frame(width: width) }
}
private struct CCResizeStudy: View {
    @ObservedObject var model: CCResizeModel
    @State private var position: Int?
    private func tile(_ id: Int) -> some View {
        Color.teal.frame(height: 30).background(CCWindowMark(id))
    }
    private func strip(_ key: Int, _ width: CGFloat?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(0..<20, id: \.self) { i in
                    let item = tile(key+i)
                    if key == 0 { item.frame(width: model.width) }
                    else if key == 100 || key == 300 { item.modifier(CCWidthFromParent()) }
                    else { item.frame(width: width) }
                }
            }
        }
    }
    var body: some View {
        VStack(spacing: 10) {
            strip(0,nil).frame(width: model.width, height: 40)
            GeometryReader { geo in
                strip(100,nil).environment(\.ccLaneWidth,geo.size.width)
            }.frame(width: model.width, height: 40)
            GeometryReader { geo in
                strip(200,geo.size.width)
            }.frame(width: model.width, height: 40)
            strip(300,nil).environment(\.ccLaneWidth,model.width)
                .frame(width: model.width, height: 40)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<20, id: \.self) { i in
                        tile(400+i).containerRelativeFrame(.horizontal)
                    }
                }.scrollTargetLayout()
            }.scrollTargetBehavior(CCPagingScrollTargetBehavior()).scrollPosition(id: $position)
                .frame(width: model.width, height: 40)
        }
    }
}

@MainActor @_cdecl("cc_selftest_layoutstudy")
public func cc_selftest_layoutstudy() {
    let log = CCRoundLog("layoutstudy", afterHost: true, timeout: 60), model = CCResizeModel()
    _ = log.host(CCResizeStudy(model: model), staged: true) { w in
        let keys = [0,100,200,300,400]
        @MainActor func compare(_ phase: String, _ ports: [UIScrollView]) {
            let b = CCWindowBox.all(w)
            let native = (0..<20).compactMap { b[$0] }.min {
                abs($0.rect.midX-w.bounds.midX) < abs($1.rect.midX-w.bounds.midX)
            }
            log.trace("\(phase) stats=\(ports.map { [$0.contentOffset.x,$0.contentSize.width] }) keys=\(b.keys.sorted())")
            for k in keys.dropFirst() {
                let mark = native.flatMap { b[k+$0.tag] }
                ccCompareWindow(log, "\(phase).\(k)", mark?.rect, native?.rect, dy: CGFloat(k/2))
                let count = mark?.scroll?.contentSize.width ?? -1
                let ref = native?.scroll?.contentSize.width ?? -2
                log.check(abs(count-ref) < 0.51, "\(phase).size\(k)", "\(ref)", "\(count)")
            }
        }
        log.afterInitialLayout(in: w) {
            let boxes = CCWindowBox.all(w)
            let ports = keys.compactMap { boxes[$0]?.scroll }
            compare("mount", ports)
            model.width = 300
            @MainActor func move(_ i: Int) {
                let pos = [0,1800,3300,-1][i]
                for s in ports {
                    let target = pos < 0 ? s.contentSize.width-s.bounds.width : CGFloat(pos)
                    s.setContentOffset(CGPoint(x: target, y: 0), animated: false)
                }
                log.afterInitialLayout(in: w) {
                    compare("jump\(i)", ports)
                    if i == 3 { log.done() } else { move(i+1) }
                }
            }
            log.afterInitialLayout(in: w) { move(0) }
        }
    }
}
#endif
