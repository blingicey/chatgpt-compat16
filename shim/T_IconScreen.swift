// An app's own symbols on screen, for T_ClaudeIcons.m: SwiftUI's Image in the first four columns, UIKit's image view in the
// others, each at 17 and 30 points, regular and bold. The ink at 30 points has to be where it is at 17, as a share of the
// size. Only numbers and names are written, no pictures.
#if targetEnvironment(simulator)
import SwiftUI
import UIKit

private let ccSide = 46
private let ccLooks: [(CGFloat, Bool)] = [(17, false), (30, false), (17, true), (30, true)]
private struct CCIconPage: View {
    let icons: [(String, Bundle)]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(icons.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { n in
                        Image(icons[row].0, bundle: icons[row].1).font(.system(size: ccLooks[n].0, weight: ccLooks[n].1 ? .bold : .regular))
                            .frame(width: CGFloat(ccSide), height: CGFloat(ccSide))
                    }
                }
            }
        }
        .foregroundColor(.black).background(Color.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).ignoresSafeArea()
    }
}

@MainActor @_cdecl("cc_test_icon_screen")
public func ccTestIconScreen(_ list: NSArray, _ done: @escaping @convention(block) (Int32) -> Void) {
    let icons = list.compactMap { ($0 as? [Any]).flatMap { a in (a[0] as? String).flatMap { s in (a[1] as? Bundle).map { (s, $0) } } } }
    guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene, !icons.isEmpty else { done(1); return }
    let window = UIWindow(windowScene: scene), host = UIHostingController(rootView: CCIconPage(icons: icons))
    host.overrideUserInterfaceStyle = .light
    window.rootViewController = host; window.windowLevel = .alert + 10; window.backgroundColor = .white; window.isHidden = false
    for (row, icon) in icons.enumerated() { for (n, look) in ccLooks.enumerated() {
        let view = UIImageView(frame: CGRect(x: (4 + n) * ccSide, y: row * ccSide, width: ccSide, height: ccSide))
        view.contentMode = .center; view.tintColor = .black
        view.image = UIImage(named: icon.0, in: icon.1, with: UIImage.SymbolConfiguration(pointSize: look.0, weight: look.1 ? .bold : .regular))
        window.addSubview(view)
    } }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
        let width = 8 * ccSide, height = icons.count * ccSide, format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        var wrong: Int32 = 0
        let w = width * 2, h = height * 2, cell = ccSide * 2
        if let cg = image.cgImage, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = c.data {
            c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            let p = data.assumingMemoryBound(to: UInt8.self)
            /// Ink, then its center from the center of the cell and its size, as shares of the point size.
            func ink(_ row: Int, _ column: Int) -> [Double] {
                var n = 0, x0 = cell, x1 = -1, y0 = cell, y1 = -1
                for y in 0..<cell { for x in 0..<cell where p[((row * cell + y) * w + column * cell + x) * 4 + 1] < 150 {
                    n += 1; x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                } }
                guard n > 0 else { return [0, 0, 0, 0, 0] }
                let size = Double(ccLooks[column % 4].0) * 2, middle = Double(cell) / 2
                return [Double(n), (Double(x0 + x1 + 1) / 2 - middle) / size, (Double(y0 + y1 + 1) / 2 - middle) / size,
                        Double(x1 - x0 + 1) / size, Double(y1 - y0 + 1) / size]
            }
            for (row, icon) in icons.enumerated() { for column in stride(from: 0, to: 8, by: 2) {
                let small = ink(row, column), big = ink(row, column + 1), stored = ink(row, column / 4 * 4)
                // Bold ones are drawn from the paths at both sizes: compare them with the stored bitmap as well.
                let ok = small[0] > 0 && big[0] > 0 && zip(small.dropFirst(), big.dropFirst()).allSatisfy { abs($0 - $1) < 0.08 }
                    && (3...4).allSatisfy { big[$0] > stored[$0] * 0.9 && big[$0] < stored[$0] * 1.3 }
                if !ok { wrong += 1 }
                func text(_ v: [Double]) -> String { "\(Int(v[0])) at " + v.dropFirst().map { String(format: "%.2f", $0) }.joined(separator: ",") }
                fputs("[GPTCompat16][pack] \(ok ? "PASS" : "FAIL") icon screen \(column < 4 ? "SwiftUI" : "UIKit") \(icon.0) \(column % 4 == 0 ? "regular" : "bold") 30pt \(text(big)); 17pt \(text(small))\n", stderr)
            } }
        } else { wrong += 1 }
        window.isHidden = true
        done(wrong)
    }
}
#endif
