import Foundation
import CoreGraphics
import CoreImage
import CoreVideo
import ImageIO

// These values are passed indirectly by the app. Keep the types resilient.
// In particular, CGF 0x512be50 and 0x512c1b4 pass output buffers in x8.
public enum CCCoordinateOrigin {
    case lowerLeft
    case upperLeft
}

public struct CCNormalizedPoint {
    private let point: CGPoint

    public init(normalizedPoint: CGPoint) { point = normalizedPoint }
    public init(x: CGFloat, y: CGFloat) {
        self.init(normalizedPoint: CGPoint(x: x, y: y))
    }
    public static var zero: Self { Self(normalizedPoint: .zero) }
    public func verticallyFlipped() -> Self {
        Self(x: point.x, y: 1 - point.y)
    }
    public func toImageCoordinates(_ imageSize: CGSize, origin: CCCoordinateOrigin) -> CGPoint {
        let source = origin == .lowerLeft ? self : verticallyFlipped()
        return CGPoint(x: source.point.x * imageSize.width, y: source.point.y * imageSize.height)
    }
}

public struct CCNormalizedRect {
    public let cgRect: CGRect

    public init(normalizedRect: CGRect) { cgRect = normalizedRect }
    public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.init(normalizedRect: CGRect(x: x, y: y, width: width, height: height))
    }
    public static var fullImage: Self { Self(x: 0, y: 0, width: 1, height: 1) }
    public func verticallyFlipped() -> Self {
        Self(x: cgRect.origin.x, y: 1 - cgRect.origin.y - cgRect.size.height,
             width: cgRect.size.width, height: cgRect.size.height)
    }
    public func toImageCoordinates(_ imageSize: CGSize, origin: CCCoordinateOrigin) -> CGRect {
        let r = origin == .lowerLeft ? cgRect : verticallyFlipped().cgRect
        return CGRect(x: r.origin.x * imageSize.width, y: r.origin.y * imageSize.height,
                      width: r.size.width * imageSize.width, height: r.size.height * imageSize.height)
    }
}

public enum CCVisionError: Error {
    case requestCancelled(String)
    case unsupportedRequest
}

// CGF asks swift_getWitnessTable for this conformance at 0x512c61c. The
// caller and callee use this protocol's own descriptor and witness together.
// iOS 16 lacks the foreground instance segmentation engine. The caller
// explicitly handles Optional<InstanceMaskObservation>.none at 0x512c6bc.
public protocol CCVisionRequest {
    associatedtype Result
    func ccNoObservation() -> Result
}

public struct CCGenerateForegroundInstanceMaskRequest: CCVisionRequest {
    public enum Revision { case revision1 }
    private let revision: Revision?
    public init(_ revision: Revision?) { self.revision = revision }
    public func ccNoObservation() -> CCInstanceMaskObservation? { nil }
}

public final class CCImageRequestHandler {
    public init(_ image: CIImage, orientation: CGImagePropertyOrientation?) {}
    public func perform<R: CCVisionRequest>(_ request: R) async throws -> R.Result {
        if Task.isCancelled {
            throw CCVisionError.requestCancelled("Cancelled")
        }
        return request.ccNoObservation()
    }
}

public struct CCInstanceMaskObservation {
    public var allInstances: IndexSet { IndexSet() }
    public func instanceAtPoint(_ point: CCNormalizedPoint) -> IndexSet { IndexSet() }
    public func generateScaledMask(for instances: IndexSet, scaledToImageFrom handler: CCImageRequestHandler) throws -> CVPixelBuffer {
        throw CCVisionError.unsupportedRequest
    }
}

// Only the metadata is needed. Producing a pixel buffer would require the
// iterative segmentation request, guarded at 0x512c910 (iOS 27).
public struct CCPixelBufferObservation {}
