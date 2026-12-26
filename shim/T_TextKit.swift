#if targetEnvironment(simulator)
import UIKit

// Independent TextKit 2 fragment drawing, without UITextView, just as in
// MarkdownTextBlockView. Never draw or read an application view in this test.
@MainActor
final class CCFragmentPage {
    let content = NSTextContentStorage()
    let manager = NSTextLayoutManager()
    let container = NSTextContainer(size: .zero)
    let storage = NSTextStorage()

    init(width: CGFloat) {
        content.textStorage = storage
        content.addTextLayoutManager(manager)
        container.lineFragmentPadding = 0
        container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        manager.textContainer = container
    }
    var range: NSTextRange { manager.documentRange }

    func append(_ text: String, _ font: UIFont) {
        content.performEditingTransaction {
            storage.append(NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: UIColor.white
            ]))
        }
    }

    @discardableResult
    func fragments(_ context: CGContext? = nil) -> (Int, CGFloat) {
        var count = 0, bottom: CGFloat = 0
        manager.enumerateTextLayoutFragments(from: range.location, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            bottom = max(bottom, frame.maxY)
            count += fragment.textLineFragments.count
            if let context {
                let surface = fragment.renderingSurfaceBounds.offsetBy(dx: frame.minX, dy: frame.minY)
                if surface.intersects(context.boundingBoxOfClipPath) { fragment.draw(at: frame.origin, in: context) }
            }
            return true
        }
        return (count, bottom)
    }

    func ink() -> Int {
        let w = 280, h = 180
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        pixels.withUnsafeMutableBytes { p in
            guard let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8,
                    bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            fragments(ctx)
            UIGraphicsPopContext()
        }
        return stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) }
    }
}

@_cdecl("cc_selftest_fragment")
@MainActor public func ccSelftestFragment() {
    let t = CCRoundLog("fragment")
    for mode in 0...7 {
        let page = CCFragmentPage(width: 250)
        page.append("逐字出现的标题应该显示全部内容。 A long second line should wrap.", .systemFont(ofSize: 18))
        let lm = page.manager
        let (lines, height) = page.fragments()
        let full = page.ink()
        func foreground(_ color: UIColor) {
            if mode & 4 == 0 {
                lm.addRenderingAttribute(.foregroundColor, value: color, for: page.range)
            } else {
                lm.setRenderingAttributes([.foregroundColor: color, .underlineColor: UIColor.clear,
                                           .underlineStyle: 0], for: page.range)
            }
        }
        foreground(.clear)
        if mode & 1 != 0 { lm.invalidateLayout(for: page.range) }
        let initial = page.ink()
        foreground(UIColor.white.withAlphaComponent(0.5))
        if mode & 2 != 0 { lm.invalidateLayout(for: page.range) }
        let mid = page.ink()
        lm.removeRenderingAttribute(.foregroundColor, for: page.range)
        if mode & 2 != 0 { lm.invalidateLayout(for: page.range) }
        let last = page.ink()
        t.check(lines > 1 && height > 36 && full > 10000, "base\(mode)", "wrapped",
                "lines=\(lines) height=\(height) ink=\(full)")
        t.check(initial < full/100 && abs(mid*2 - full) < full/10 && abs(last - full) < full/100,
                "fade\(mode)", "0,half,full", "ink=\(initial),\(mid),\(last) ref=\(full)")
    }
    t.done()
}
#endif
