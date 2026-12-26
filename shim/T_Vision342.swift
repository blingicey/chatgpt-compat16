#if targetEnvironment(simulator)
import Foundation
import CoreImage
import Darwin

@inline(never)
private func ccRunVisionRequest<R: CCVisionRequest>(_ handler: CCImageRequestHandler, _ request: R) async throws -> R.Result {
    try await handler.perform(request)
}

@MainActor @_cdecl("cc_selftest_vision342")
public func cc_selftest_vision342() {
    let log = CCRoundLog("vision342")
    // In addition to exercising the Swift implementations, verify the aliases
    // the app needs for metadata, enum tags, conformance and async calls.
    var info = Dl_info()
    _ = dladdr(#dsohandle, &info)
    let image = info.dli_fname.flatMap { dlopen($0, RTLD_NOLOAD | RTLD_LAZY) }
    let aliases = [
        "$s6Vision0A5ErrorO16requestCancelledyACSScACmFWC",
        "$s6Vision16CoordinateOriginO9lowerLeftyA2CmFWC",
        "$s6Vision22PixelBufferObservationVMn",
        "$s6Vision23InstanceMaskObservationVMn",
        "$s6Vision37GenerateForegroundInstanceMaskRequestV8RevisionOMn",
        "$s6Vision37GenerateForegroundInstanceMaskRequestVAA0aF0AAMc",
        "$s6Vision19ImageRequestHandlerC7performy6ResultQzxYaKAA0aC0RzlF",
        "$s6Vision19ImageRequestHandlerC7performy6ResultQzxYaKAA0aC0RzlFTu",
    ]
    let missing = aliases.filter { name in
        var resolved = Dl_info()
        guard let image, let symbol = dlsym(image, name), dladdr(symbol, &resolved) != 0 else { return true }
        return resolved.dli_fbase != info.dli_fbase
    }
    if let image { dlclose(image) }
    log.check(missing.isEmpty, "aliases", "all critical symbols in this library", "missing=\(missing)")

    let size = CGSize(width: 640, height: 480)
    let p = CCNormalizedPoint(normalizedPoint: CGPoint(x: 0.25, y: 0.125))
    let flipped = p.verticallyFlipped().toImageCoordinates(size, origin: .lowerLeft)
    log.check(flipped == CGPoint(x: 160, y: 420) && p.toImageCoordinates(size, origin: .upperLeft) == flipped,
              "point", "same position with opposite origins", "\(flipped)")
    let zero = CCNormalizedPoint.zero.toImageCoordinates(size, origin: .lowerLeft)
    let outside = CCNormalizedPoint(x: -0.25, y: 1.5).toImageCoordinates(size, origin: .lowerLeft)
    log.check(zero == .zero && outside == CGPoint(x: -160, y: 720), "range", "no clamping", "\(zero) \(outside)")
    let rect = CCNormalizedRect(normalizedRect: CGRect(x: 0.125, y: 0.25, width: 0.375, height: 0.125))
    let converted = rect.verticallyFlipped().toImageCoordinates(size, origin: .lowerLeft)
    log.check(converted == CGRect(x: 80, y: 300, width: 240, height: 60) &&
              converted == rect.toImageCoordinates(size, origin: .upperLeft),
              "rect", "flip the far edge and preserve size", "\(converted)")
    let full = CCNormalizedRect.fullImage.toImageCoordinates(size, origin: .lowerLeft)
    log.check(rect.verticallyFlipped().verticallyFlipped().cgRect == rect.cgRect &&
              full == CGRect(origin: .zero, size: size), "roundtrip", "original rectangle and full image", "\(full)")

    let handler = CCImageRequestHandler(CIImage(color: CIColor(red: 0, green: 0, blue: 0)), orientation: nil)
    let request = CCGenerateForegroundInstanceMaskRequest(nil)
    let empty = CCInstanceMaskObservation()
    let intersection = empty.instanceAtPoint(p).intersection(empty.allInstances)
    log.check(intersection.isEmpty, "instances", "no fabricated instances", "count=\(intersection.count)")
    var unsupported = false
    do { _ = try empty.generateScaledMask(for: intersection, scaledToImageFrom: handler) }
    catch CCVisionError.unsupportedRequest { unsupported = true }
    catch {}
    log.check(unsupported, "scaled", "unsupported mask throws", "unsupported=\(unsupported)")
    Task { @MainActor in
        do {
            let mask: CCInstanceMaskObservation? = try await ccRunVisionRequest(handler, request)
            log.check(mask == nil, "request", "no foreground observation", "empty=\(mask == nil)")
        } catch {
            log.check(false, "request", "no foreground observation", "threw")
        }
        // Both jobs are isolated to MainActor. Cancel before yielding to the child.
        let child = Task { @MainActor () -> Bool in
            do { _ = try await ccRunVisionRequest(handler, request) }
            catch CCVisionError.requestCancelled(let reason) { return !reason.isEmpty }
            catch {}
            return false
        }
        child.cancel()
        let cancelled = await child.value
        log.check(cancelled, "cancelled", "requestCancelled with associated String", "\(cancelled)")
        log.done()
    }
}
#endif
