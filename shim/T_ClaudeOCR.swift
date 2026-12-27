#if targetEnvironment(simulator)
// CC_SELFTEST=claudeocr: the app's RecognizeTextRequest (shim/ClaudeMedia.swift) on local synthetic images.
// Upright and rotated text are recognised through VNRecognizeTextRequest, a blank image gives no observation,
// a cancelled task ends with CancellationError, and the corner/box conversion matches the drawn text.
import Foundation
import ImageIO
import UIKit
import Vision

private func ccTextImage(_ text: String, rotated: Bool) -> CGImage? {
    let size = CGSize(width: 640, height: 200)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let upright = UIGraphicsImageRenderer(size: size, format: format).image { context in
        UIColor.white.setFill()
        context.fill(CGRect(origin: .zero, size: size))
        (text as NSString).draw(at: CGPoint(x: 30, y: 40), withAttributes: [
            .font: UIFont.boldSystemFont(ofSize: 72), .foregroundColor: UIColor.black,
        ])
    }
    guard let image = upright.cgImage else { return nil }
    guard rotated else { return image }
    // Pixels turned by a quarter.
    let turned = CGSize(width: size.height, height: size.width)
    let context = CGContext(data: nil, width: Int(turned.width), height: Int(turned.height), bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    context?.translateBy(x: turned.width / 2, y: turned.height / 2)
    context?.rotate(by: -.pi / 2)
    context?.draw(image, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
    return context?.makeImage()
}

private func ccBlankImage() -> CGImage? {
    let context = CGContext(data: nil, width: 320, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    context?.setFillColor(gray: 1, alpha: 1)
    context?.fill(CGRect(x: 0, y: 0, width: 320, height: 120))
    return context?.makeImage()
}

@MainActor @_cdecl("cc_selftest_claudeocr")
public func ccSelftestClaudeOCR() {
    let log = CCRoundLog("claudeocr", afterHost: true)
    // Cold UIKit text rendering and color conversion can take most of the
    // recognition budget. Keep setup and each Vision operation bounded
    // separately; no change to the image checks or the Vision adapter.
    var phase = 0
    func begin(_ stage: String) {
        phase += 1
        let current = phase
        log.trace(stage)
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
            guard phase == current else { return }
            log.check(false, "deadline", "stage within 25 s", stage)
            log.done()
        }
    }
    begin("setup")
    Task { @MainActor in
        defer { phase += 1 }
        var request = CCVisionRecognizeTextRequest(nil)
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = false
        let baseline = VNRecognizeTextRequest().minimumTextHeight
        let unset = request.makeNativeRequest()
        var configured = request
        configured.minimumTextHeightFraction = 0
        let zero = configured.makeNativeRequest()
        configured.minimumTextHeightFraction = 0.125
        configured.automaticallyDetectsLanguage = true
        configured.usesLanguageCorrection = true
        let explicit = configured.makeNativeRequest()
        log.check(request.minimumTextHeightFraction == baseline && unset.minimumTextHeight == baseline &&
                  !unset.usesLanguageCorrection && !unset.automaticallyDetectsLanguage &&
                  zero.minimumTextHeight == 0 && explicit.minimumTextHeight == 0.125 &&
                  explicit.usesLanguageCorrection && explicit.automaticallyDetectsLanguage,
                  "ocr.threshold", "native default, explicit zero and configured request",
                  "native=\(baseline) unset=\(unset.minimumTextHeight) zero=\(zero.minimumTextHeight) explicit=\(explicit.minimumTextHeight)")
        guard let upright = ccTextImage("HELLO 16", rotated: false), let turned = ccTextImage("HELLO 16", rotated: true),
              let blank = ccBlankImage() else {
            log.check(false, "ocr.images", "three images", "render failed"); log.done(); return
        }
        do {
            begin("upright")
            let found = try await request.perform(on: upright, orientation: nil)
            let text = found.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
            let size = CGSize(width: upright.width, height: upright.height)
            let box = found.first.map { $0.boundingBox.toImageCoordinates(size, origin: .upperLeft) } ?? .zero
            let corner = found.first.map { $0.topLeft.toImageCoordinates(size, origin: .upperLeft) } ?? .zero
            let shared = found.first.map { item in
                // Vertical flipping can round the last bit of the y coordinate.
                let other = item.g16_boundingBox.toImageCoordinates(size, origin: .upperLeft)
                return other.size == box.size && other.minX == box.minX && abs(other.minY - box.minY) < 0.001 &&
                item.g16_topLeft.toImageCoordinates(size, origin: .upperLeft) == corner &&
                item.g16_bottomLeft.toImageCoordinates(size, origin: .upperLeft) ==
                    item.bottomLeft.toImageCoordinates(size, origin: .upperLeft) &&
                item.g16_bottomRight.toImageCoordinates(size, origin: .upperLeft) ==
                    item.bottomRight.toImageCoordinates(size, origin: .upperLeft)
            } ?? false
            log.check(shared, "ocr.shared", "shared coordinates match OCR", "match=\(shared)")
            // The text was drawn from (30, 40) in top-left coordinates, 72 pt high.
            log.check(text.uppercased().contains("HELLO") && box.minX < 120 && box.minY < 100 && box.maxY > 60 &&
                      abs(corner.x - box.minX) < 40 && abs(corner.y - box.minY) < 40,
                      "ocr.upright", "HELLO near the drawn origin",
                      "observations=\(found.count) chars=\(text.count) box=\(Int(box.minX)),\(Int(box.minY)),\(Int(box.maxY))")
        } catch { log.check(false, "ocr.upright", "result", "\(type(of: error))") }
        do {
            // Either quarter turn may restore readable text (Vision also reads text upside down).
            var hits: [String] = []
            for (name, orientation) in [("left", CGImagePropertyOrientation.left), ("right", .right)] {
                begin(name)
                let found = try await request.perform(on: turned, orientation: orientation)
                let text = found.compactMap { $0.topCandidates(3).first?.string }.joined(separator: " ")
                if text.uppercased().contains("HELLO") { hits.append(name) }
            }
            log.check(!hits.isEmpty, "ocr.rotated", "HELLO with a quarter-turn orientation", "\(hits)")
        } catch { log.check(false, "ocr.rotated", "result", "\(type(of: error))") }
        do {
            begin("blank")
            let found = try await request.perform(on: blank, orientation: .up)
            log.check(found.isEmpty, "ocr.blank", "no observation", "\(found.count)")
        } catch { log.check(false, "ocr.blank", "empty result", "\(type(of: error))") }
        begin("cancellation")
        let fixed = request
        let cancelled = Task { try await fixed.perform(on: upright, orientation: nil) }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            log.check(false, "ocr.cancel", "CancellationError", "returned")
        } catch {
            log.check(error is CancellationError, "ocr.cancel", "CancellationError", "\(type(of: error))")
        }
        let item = CCVisionRecognizedTextObservation()
        log.check(item.topCandidates(5).isEmpty && item.topCandidates(-1).isEmpty, "ocr.default", "empty value",
                  "empty=\(item.topCandidates(5).isEmpty)")
        log.trace("finished")
        log.done()
    }
}
#endif
