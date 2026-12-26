#if targetEnvironment(simulator)
import SwiftUI
import UIKit
import Observation

// Synthetic fixed-width conversation cell. Only this view and the app's
// MarkdownTextBlockView should exercise the compatibility draw path.
private struct ReplyPart {
    let text: String
    let marker: String
    let bold: Bool
    init(_ text: String, marker: String = "", bold: Bool = false) {
        self.text = text
        self.marker = marker
        self.bold = bold
    }
    static let parts = [
        ReplyPart("这是一段逐步追加的中文正文。每一行都需要换行显示。继续添加不同的内容，直到最后一个字也完整可见。"),
        ReplyPart("1. This is a long heading across several lines with a visible ending.", bold: true),
        ReplyPart("有序列表第一项的内容也很长，下一行应该对齐到正文的开头并且不被裁切。", marker: "\t1.\t"),
        ReplyPart("An ordered item spanning several lines, with a second sentence to test the trailing edge.", marker: "\t2.\t")
    ]
    func string(_ count: Int) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        if !marker.isEmpty {
            style.tabStops = [NSTextTab(textAlignment: .right, location: 22),
                              NSTextTab(textAlignment: .left, location: 32)]
            style.headIndent = 32
        }
        let value = NSMutableAttributedString(string: marker + String(text.prefix(count)),
            attributes: [.paragraphStyle: style, .foregroundColor: UIColor.white,
                         .font: bold ? UIFont.boldSystemFont(ofSize: 20) : UIFont.systemFont(ofSize: 17)])
        if !marker.isEmpty {
            value.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: 17),
                               range: NSRange(location: 0, length: marker.utf16.count))
        }
        return value
    }
}

@objc(CCReplyBlockView)
private final class ReplyView: UIView {
    let page = CCFragmentPage(width: 320)
    var index = -1
    var draws = 0, updates = 0, reveals = 0
    private var pending: [(NSRange, CFTimeInterval)] = []
    private var link: CADisplayLink?
    private(set) var measuredWidth: CGFloat = 0

    func measure(_ width: CGFloat) -> CGSize {
        if width != page.container.size.width {
            page.container.size.width = width
        }
        let height = page.fragments().1
        return CGSize(width: width, height: ceil(height))
    }

    func apply(index: Int, count: Int) {
        let part = ReplyPart.parts[index]
        self.index = index
        let next = part.string(count)
        let old = page.storage.length
        guard next.length > old else { return }
        let extra = NSRange(location: old, length: next.length - old)
        page.content.performEditingTransaction {
            page.storage.append(next.attributedSubstring(from: extra))
        }
        updates += 1
        let lo = max(old, part.marker.utf16.count)
        if lo < next.length {
            pending.append((NSRange(location: lo, length: next.length - lo), CACurrentMediaTime()))
            if link == nil {
                let display = CADisplayLink(target: self, selector: #selector(tick))
                display.add(to: .main, forMode: .common)
                link = display
            }
            tick()
        }
        invalidateIntrinsicContentSize()
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let start = page.range.location
        let lm = page.manager
        pending.removeAll { entry in
            let (range, time) = entry
            guard let lo = lm.location(start, offsetBy: range.location),
                  let hi = lm.location(lo, offsetBy: range.length),
                  let span = NSTextRange(location: lo, end: hi) else { return true }
            let progress = min(1, (now - time) / 0.19)
            let a = CCUnitCurve.easeInOut.value(at: progress)
            if progress < 1 {
                let base = Color(uiColor: UIColor.white.withAlphaComponent(a))
                let accent = Color(uiColor: UIColor.cyan.withAlphaComponent(a))
                let color = UIColor(base.mix(with: accent, by: 1 - a, in: CCGradientColorSpace.perceptual))
                lm.setRenderingAttributes([.foregroundColor: color, .underlineColor: UIColor.clear,
                                            .underlineStyle: 0], for: span)
            } else {
                lm.removeRenderingAttribute(.foregroundColor, for: span)
                reveals += 1
            }
            return progress >= 1
        }
        setNeedsDisplay()
        if pending.isEmpty { link?.invalidate(); link = nil }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        draws += 1
        page.fragments(ctx)
    }
    func proposal(_ width: CGFloat) -> CGSize {
        measuredWidth = width
        return measure(width)
    }
}

@available(iOS 17, *)
private struct ReplyBlock: UIViewRepresentable {
    let index: Int
    let count: Int
    func makeUIView(context: Context) -> ReplyView {
        let view = ReplyView()
        view.backgroundColor = .black
        view.isOpaque = true
        view.registerForTraitChanges([CCUITraitUserInterfaceStyle.self]) {
            (target: ReplyView, _: UITraitCollection) in target.setNeedsDisplay()
        }
        return view
    }
    func updateUIView(_ view: ReplyView, context: Context) {
        view.apply(index: index, count: count)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ReplyView, context: Context) -> CGSize? {
        guard let w = proposal.width, w > 0, w.isFinite else { return nil }
        return uiView.proposal(w)
    }
}

// Compare the s12 delivery code (61bc6c1) and the shipping modifier with
// identical models, layout and drawing. The callback consumes its arguments.
private struct ReplyChange12: ViewModifier {
    let value: Bool
    let action: (Bool, Bool) -> Void
    @State private var old: Bool?
    func body(content: Content) -> some View {
        content.onAppear {
            if old == nil { old = value; action(value, value) }
        }.onChange(of: value, perform: { new in
            let prev = old ?? new
            old = new
            action(prev, new)
        })
    }
}

@available(iOS 17, *)
private struct ReplyStack: View {
    let counts: [Int]
    let legacy: Bool
    let record: (Bool, Bool) -> Void
    @CCLazyState var width: CGFloat = 0
    var body: some View {
        let done = counts.count == ReplyPart.parts.count && counts.last == ReplyPart.parts.last?.text.count
        let stack = VStack(alignment: .leading, spacing: 0) {
            ForEach(counts.indices, id: \.self) { i in
                ReplyBlock(index: i, count: counts[i])
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        if legacy {
            stack.modifier(ReplyChange12(value: done, action: record))
        } else {
            stack.modifier(CCOnChange(value: done, initial: true, action: record))
        }
    }
}

@available(iOS 17, *)
private final class ReplyModel: Observable, @unchecked Sendable {
    let registrar = ObservationRegistrar()
    private var current = [1]
    var counts: [Int] {
        registrar.access(self, keyPath: \.counts)
        return current
    }
    func update(_ values: [Int]) {
        registrar.withMutation(of: self, keyPath: \.counts) { current = values }
    }
    var seen = [Bool]()
    var renders = 0
    var latest = [Int]()
}

@available(iOS 17, *)
private struct ReplyRow: View {
    let model: CCBindable<ReplyModel>
    let legacy: Bool
    @Environment(\.colorScheme) var scheme
    var body: some View {
        let m = model.wrappedValue
        let values = m.counts
        m.renders += 1
        m.latest = values
        let blocks = ReplyStack(counts: values, legacy: legacy, record: { _, done in m.seen.append(done) })
        return Group(subviews: blocks) { (rows: CCSubviewsCollection) in
            VStack(spacing: 0) {
                ForEach(rows) { row in row }
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(scheme == .dark ? Color.black : Color.gray)
    }
}

@available(iOS 17, *)
private struct ReplyList: UIViewRepresentable {
    let model: ReplyModel
    let legacy: Bool

    @MainActor final class Coordinator: NSObject, UICollectionViewDataSource {
        let parent: ReplyList
        init(_ parent: ReplyList) { self.parent = parent }
        func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { 1 }
        func collectionView(_ view: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = view.dequeueReusableCell(withReuseIdentifier: "row", for: indexPath)
            cell.contentConfiguration = UIHostingConfiguration {
                ReplyRow(model: CCBindable(parent.model), legacy: parent.legacy)
            }.margins(.all, 0)
            return cell
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UICollectionView {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(100))
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        let layout = UICollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: group))
        let list = UICollectionView(frame: .zero, collectionViewLayout: layout)
        list.overrideUserInterfaceStyle = .dark
        list.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "row")
        list.dataSource = context.coordinator
        return list
    }
    func updateUIView(_ view: UICollectionView, context: Context) {}
}

@MainActor private func replyInk(in size: CGSize, draw: (CGContext) -> Void) -> [Int] {
    let scale = UIScreen.main.scale
    let w = Int(ceil(size.width * scale)), h = Int(ceil(size.height * scale))
    var values = [Int](repeating: 0, count: h)
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    pixels.withUnsafeMutableBytes { p in
        guard let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        UIGraphicsPushContext(ctx)
        draw(ctx)
        UIGraphicsPopContext()
    }
    for i in values.indices {
        let offset = i*w*4
        for x in 0..<w { values[i] += Int(pixels[offset + 4*x]) }
    }
    return values
}

@available(iOS 17, *)
@MainActor private func reply(_ legacy: Bool) {
    let name = legacy ? "reply12" : "reply13"
    let log = CCRoundLog(name, afterHost: true)
    let model = ReplyModel()
    let root = ReplyList(model: model, legacy: legacy).background(CCObsPumpView())
    guard let window = log.host(root) else { return }
    log.afterInitialLayout(in: window) {
        var totals = [Int]()
        var steps = [[Int]]()
        for part in ReplyPart.parts {
            for end in stride(from: 5, to: part.text.count, by: 5) { steps.append(totals + [end]) }
            totals.append(part.text.count)
            steps.append(totals)
        }
        let original = ccTestRebuildCount
        let start = DispatchTime.now()
        for (i, values) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: start + Double(i + 1) / 24) {
                model.update(values)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: start + Double(steps.count) / 32) {
            let first = CCRoundLog.find(ReplyView.self, in: window)
            let ink = first.map { block in
                replyInk(in: block.bounds.size) { ctx in block.layer.render(in: ctx) }.reduce(0,+)
            } ?? 0
            log.check(ink > 10000 && model.latest != totals && model.latest.count >= 2,
                      "during", "visible text before stream completion", "ink=\(ink) parts=\(model.latest.count)")
        }
        DispatchQueue.main.asyncAfter(deadline: start + Double(steps.count) / 24 + 1.1) {
            let final = model.seen.last == true
            log.check(final && model.latest == totals && model.renders > 4 && ccTestRebuildCount == original, "delivered",
                      "observed growing row and final callback", "renders=\(model.renders) changes=\(model.seen) finalRow=\(model.latest == totals) roots=\(ccTestRebuildCount-original)")
            guard let list = CCRoundLog.find(UICollectionView.self, in: window), let cell = list.visibleCells.first else {
                log.check(false, "list", "visible cell", "absent"); log.done(); return
            }
            var blocks = [ReplyView]()
            func visit(_ v: UIView) {
                if let view = v as? ReplyView { blocks.append(view) }
                else { v.subviews.forEach(visit) }
            }
            visit(cell)
            blocks.sort { $0.index < $1.index }
            log.check(blocks.map(\.index) == Array(totals.indices), "blocks", "all blocks",
                      "indices=\(blocks.map(\.index)) size=\(cell.bounds.size)")
            var bottom: CGFloat = 0
            for block in blocks {
                let i = block.index
                guard totals.indices.contains(i) else { continue }
                let rect = block.convert(block.bounds, to: cell)
                let w = rect.width
                let ok = w > 100 && w <= list.bounds.width && rect.height > 0 && rect.height < 1000
                let viewport = block.convert(block.bounds, to: list)
                var visible = true, ancestor: UIView? = block
                while let v = ancestor {
                    let frame = block.convert(block.bounds, to: v)
                    if v.isHidden || v.alpha < 0.999 || (v.clipsToBounds &&
                        !v.bounds.insetBy(dx: -1, dy: -1).contains(frame)) { visible = false }
                    ancestor = v.superview
                }
                log.check(ok && visible && list.bounds.insetBy(dx: -1, dy: -1).contains(viewport)
                          && cell.bounds.insetBy(dx: -1, dy: -1).contains(rect)
                          && rect.minY >= bottom - 1 && abs(w - block.measuredWidth) < 1,
                          "fit\(i)", "inside cell and viewport, no overlap",
                          "frame=\(rect) proposal=\(block.measuredWidth) visible=\(visible)")
                bottom = rect.maxY
                guard ok else { continue }
                let fresh = CCFragmentPage(width: w)
                let expected = ReplyPart.parts[i].string(totals[i])
                fresh.content.performEditingTransaction { fresh.storage.append(expected) }
                let (count, height) = fresh.fragments()
                log.check(block.updates >= 2 && block.page.storage.string == expected.string, "append\(i)",
                          "growing attributed content including last chunk", "updates=\(block.updates) complete=\(block.page.storage.string == expected.string)")
                log.check(count > 1 && abs(rect.height - ceil(height)) <= 1 && block.page.storage.string == expected.string,
                          "wrap\(i)", "all lines, full height", "lines=\(count) actual=\(rect.height) reference=\(height)")
                // Compare each row of the committed backing layer to a new
                // layout with no rendering attributes. Do not redraw the view.
                let canvas = CGSize(width: w, height: max(rect.height, ceil(height)))
                let got = replyInk(in: canvas) { ctx in block.layer.render(in: ctx) }
                let wanted = replyInk(in: canvas) { ctx in fresh.fragments(ctx) }
                let total = wanted.reduce(0,+)
                let ink = got.reduce(0,+)
                let lastLine = max(1, got.count / max(1, count))
                let tail = got.suffix(lastLine).reduce(0,+)
                let referenceTail = wanted.suffix(lastLine).reduce(0,+)
                let error = zip(got, wanted).reduce(0) { $0 + abs($1.0 - $1.1) }
                log.check(total > 10000 && abs(ink - total) < total / 12 && error < total / 4 && referenceTail > 5000
                          && abs(tail - referenceTail) < referenceTail / 12
                          && block.draws > 0 && block.updates >= 2 && block.reveals == block.updates,
                          "opacity\(i)", "full ink including last line",
                          "ink=\(ink)/\(total) rowError=\(error) tail=\(tail)/\(referenceTail) draws=\(block.draws) updates=\(block.updates) reveals=\(block.reveals)")
            }
            let image = UIGraphicsImageRenderer(bounds: list.bounds).image { context in
                list.layer.render(in: context.cgContext)
            }
            try? image.pngData()?.write(to: URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("cc_out/\(name).png"))
            for (i, curve) in [CCUnitCurve.easeIn, .easeInOut, .linear, .easeOut].enumerated() {
                let a = curve.value(at: 0), b = curve.value(at: 1)
                log.check(a == 0 && b == 1, "endpoints\(i)", "exact 0 and 1", "\(a) \(b)")
            }
            log.done()
        }
    }
}

@available(iOS 17, *)
@MainActor @_cdecl("cc_selftest_reply12") public func ccSelftestReply12() { reply(true) }
@available(iOS 17, *)
@MainActor @_cdecl("cc_selftest_reply13") public func ccSelftestReply13() { reply(false) }
#endif
