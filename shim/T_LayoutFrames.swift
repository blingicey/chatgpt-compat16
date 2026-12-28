#if targetEnvironment(simulator)
import SwiftUI
import UIKit

// Match two rows in window coordinates. The only translation allowed is the
// known distance between identical slots in the fixture's outer VStack.
final class CCWindowBox: UIView {
    private(set) var first: CGSize?
    override func layoutSubviews() {
        super.layoutSubviews()
        if window != nil, first == nil, !bounds.isEmpty { first = bounds.size }
    }
    var scroll: UIScrollView? {
        var p = superview
        while let v = p {
            if let s = v as? UIScrollView { return s }
            p = v.superview
        }
        return nil
    }
    var rect: CGRect { convert(bounds, to: window) }
    var visible: CGRect {
        var r = rect, p = superview
        while let v = p {
            if v.clipsToBounds { r = r.intersection(v.convert(v.bounds, to: window)) }
            p = v.superview
        }
        return r
    }
    static func all(_ root: UIView) -> [Int: CCWindowBox] {
        var boxes = [Int: CCWindowBox]()
        func visit(_ v: UIView) {
            if let box = v as? CCWindowBox { boxes[box.tag] = box }
            v.subviews.forEach(visit)
        }
        visit(root)
        return boxes
    }
}
struct CCWindowMark: UIViewRepresentable {
    let key: Int
    init(_ key: Int) { self.key = key }
    func makeUIView(context: Context) -> CCWindowBox {
        let box = CCWindowBox()
        box.isUserInteractionEnabled = false
        return box
    }
    func updateUIView(_ box: CCWindowBox, context: Context) { box.tag = key }
}
@MainActor
func ccCompareWindow(_ log: CCRoundLog, _ name: String, _ measured: CGRect?, _ reference: CGRect?,
                     dy: CGFloat = 0) {
    let a = measured ?? .zero, b = (reference ?? .zero).offsetBy(dx: 0, dy: dy)
    let ok = !a.isEmpty && !b.isEmpty && abs(a.minX-b.minX) < 0.51 && abs(a.minY-b.minY) < 0.51
        && abs(a.width-b.width) < 0.51 && abs(a.height-b.height) < 0.51
    log.check(ok, name, "\(b)", "\(a)")
}

private final class CCFrameInputs: ObservableObject {
    @Published var width: CGFloat = 240
}

private struct CCRelativeRows: View {
    @ObservedObject var model: CCFrameInputs
    // OverviewCardShelf: Group -> HStack -> paired subviews, capped to the
    // available viewport. Only the reference knows the enclosing width.
    @ViewBuilder private func shelf(_ native: Bool) -> some View {
        if native {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach([0,2,4], id: \.self) { i in
                        VStack(spacing: 4) {
                            ForEach(i..<min(i+2, 5), id: \.self) { j in
                                Color.blue.frame(height: 18).background(CCWindowMark(100+j))
                            }
                        }.frame(width: min(model.width, 256))
                    }
                }
            }
            .scrollIndicators(.hidden).fixedSize(horizontal: false, vertical: true)
            .frame(width: model.width, height: 52)
        } else {
            ScrollView(.horizontal) {
                Group(subviews: ForEach(0..<5, id: \.self) { i in
                    Color.blue.frame(height: 18).background(CCWindowMark(i))
                }) { children in
                    HStack(spacing: 8) {
                        ForEach([0,2,4], id: \.self) { i in
                            let slice = children[i..<min(i+2, children.endIndex)]
                            VStack(spacing: 4) { ForEach(slice) { $0 } }
                                .containerRelativeFrame(.horizontal) { width, _ in min(width, 256) }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden).fixedSize(horizontal: false, vertical: true)
            .scrollClipDisabled()
            .contentMargins(.bottom, 0, for: CCContentMarginPlacement.scrollContent)
            .frame(width: model.width, height: 52)
        }
    }

    @ViewBuilder private func pages(_ native: Bool) -> some View {
        if native {
            // Keep the control independent of the pager, including its
            // proposal timing. The only width input here is the test model.
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<20, id: \.self) { i in
                        Color.green.frame(height: 30).background(CCWindowMark(110+i))
                            .frame(width: model.width)
                    }
                }
            }.frame(width: model.width, height: 40)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<20, id: \.self) { i in
                        Color.green.frame(height: 30).background(CCWindowMark(10+i))
                            .containerRelativeFrame(.horizontal)
                    }
                }.scrollTargetLayout()
            }.scrollTargetBehavior(CCPagingScrollTargetBehavior())
                .frame(width: model.width, height: 40)
        }
    }

    private func split(_ native: Bool) -> some View {
        let k = native ? 140 : 40
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { i in
                    let cell = Color.red.frame(height: 28).background(CCWindowMark(k+i))
                    if native { cell.frame(width: (model.width-12)/2) }
                    else { cell.containerRelativeFrame(.horizontal, count: 2, span: 1, spacing: 12) }
                }
            }
        }.frame(width: model.width, height: 40)
    }
    private func vertical(_ native: Bool) -> some View {
        ScrollView(showsIndicators: false) {
            let content = Color.orange.frame(width: 56).background(CCWindowMark(native ? 150 : 50))
            if native { content.frame(height: 68) }
            else { content.containerRelativeFrame(.vertical) }
        }.frame(width: 110, height: 68)
    }
    var body: some View {
        VStack(spacing: 8) {
            shelf(false)
            shelf(true)
            pages(false)
            pages(true)
            split(false)
            split(true)
            vertical(false)
            vertical(true)
        }
    }
}

@MainActor @_cdecl("cc_selftest_layoutframes")
public func cc_selftest_layoutframes() {
    let log = CCRoundLog("layoutframes", afterHost: true, timeout: 25), inputs = CCFrameInputs()
    _ = log.host(CCRelativeRows(model: inputs), staged: true) { w in
        @MainActor func inspect(_ phase: String) -> [Int: CCWindowBox] {
            let b = CCWindowBox.all(w)
            for k in [0,1,2,4,10,40,41,50] {
                ccCompareWindow(log, "\(phase).\(k)", b[k]?.rect, b[k+100]?.rect,
                                dy: k < 10 ? -60 : k == 50 ? -76 : -48)
            }
            let ports = [10,110].compactMap { b[$0]?.scroll }
            log.trace("\(phase) sizes=\(ports.map { [$0.contentOffset.x,$0.contentSize.width,$0.bounds.width] }) keys=\(b.keys.sorted())")
            return b
        }
        log.afterInitialLayout(in: w) {
            let initial = inspect("mount")
            for k in [0,10,40,50] {
                let a = initial[k]?.first, b = initial[k+100]?.first
                log.check(a != nil && a == b, "first.\(k)", "\(String(describing:b))", "\(String(describing:a))")
            }
            inputs.width = 300
            log.afterInitialLayout(in: w) {
                let b = inspect("resize")
                for k in [0,10,40,50] {
                    log.check(initial[k] != nil && initial[k] === b[k], "identity.\(k)", "same", "\(initial[k] === b[k])")
                }
                let ports = [10,110].compactMap { b[$0]?.scroll }
                for port in ports { port.setContentOffset(CGPoint(x: 1800, y: 0), animated: false) }
                log.afterInitialLayout(in: w) {
                    let late = CCWindowBox.all(w)
                    log.trace("ports=\(ports.map { [$0.contentOffset.x,$0.contentSize.width,$0.bounds.width] }) keys=\(late.keys.sorted())")
                    // A resized LazyHStack can still estimate its offscreen
                    // lengths using the old width. Compare against the actual
                    // native page at this offset, never an assumed page number.
                    let nearest = (113..<130).compactMap { late[$0] }.min {
                        abs($0.rect.midX-w.bounds.midX) < abs($1.rect.midX-w.bounds.midX)
                    }
                    let actual = nearest.flatMap { late[$0.tag-100] }
                    ccCompareWindow(log, "reuse", actual?.rect, nearest?.rect, dy: -48)
                    log.check(actual?.first?.width == 300 && nearest?.rect.width == 300,
                              "reuse.first", "300", "\(actual?.first?.width ?? -1)")
                    let x = actual?.scroll?.contentOffset.x ?? -1
                    log.check(abs(x-1800) < 0.51, "position", "1800", "\(x)")
                    // The visible page and the lazy offscreen estimate can
                    // settle on different frames. Inspect both, then scroll
                    // again and go to each strip's own trailing boundary.
                    @MainActor func compare(_ phase: String) {
                        let marks = CCWindowBox.all(w)
                        let reference = (110..<130).compactMap { marks[$0] }.min {
                            abs($0.rect.midX-w.bounds.midX) < abs($1.rect.midX-w.bounds.midX)
                        }
                        let candidate = reference.flatMap { marks[$0.tag-100] }
                        let stats = ports.map { [$0.contentOffset.x,$0.contentSize.width] }
                        log.trace("\(phase) ports=\(stats) keys=\(marks.keys.sorted())")
                        ccCompareWindow(log, phase+".frame", candidate?.rect, reference?.rect, dy: -48)
                        let a = ports.first, b = ports.last
                        log.check(ports.count == 2 && abs((a?.contentSize.width ?? -1)-(b?.contentSize.width ?? -2)) < 0.51,
                                  phase+".width", "\(b?.contentSize.width ?? -1)", "\(a?.contentSize.width ?? -1)")
                        log.check(ports.count == 2 && abs((a?.contentOffset.x ?? -1)-(b?.contentOffset.x ?? -2)) < 0.51,
                                  phase+".offset", "\(b?.contentOffset.x ?? -1)", "\(a?.contentOffset.x ?? -1)")
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                        compare("settled")
                        for s in ports { s.setContentOffset(CGPoint(x: 3300, y: 0), animated: false) }
                        log.afterInitialLayout(in: w) {
                            compare("next")
                            for s in ports {
                                let end = max(0, s.contentSize.width-s.bounds.width)
                                s.setContentOffset(CGPoint(x: end, y: 0), animated: false)
                            }
                            log.afterInitialLayout(in: w) {
                                compare("end")
                                log.done()
                            }
                        }
                    }
                }
            }
        }
    }
}
#endif
