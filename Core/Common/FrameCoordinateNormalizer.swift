import CoreGraphics
import Foundation

/// Maps tap/drag locations on an aspect-fitted preview onto image pixels.
enum FrameCoordinateNormalizer {
    static func aspectFitRect(imageSize: CGSize, in viewSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, viewSize.width > 0, viewSize.height > 0 else {
            return .zero
        }
        let scale = min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(
            x: (viewSize.width - width) / 2,
            y: (viewSize.height - height) / 2,
            width: width,
            height: height
        )
    }

    static func pixelPoint(
        viewPoint: CGPoint,
        viewSize: CGSize,
        imageSize: CGSize
    ) -> PixelPoint? {
        let fitted = aspectFitRect(imageSize: imageSize, in: viewSize)
        guard fitted.width > 0, fitted.height > 0 else { return nil }
        let clampedX = min(max(viewPoint.x, fitted.minX), fitted.maxX)
        let clampedY = min(max(viewPoint.y, fitted.minY), fitted.maxY)
        let nx = (clampedX - fitted.minX) / fitted.width
        let ny = (clampedY - fitted.minY) / fitted.height
        return PixelPoint(
            x: Double(nx) * Double(imageSize.width),
            y: Double(ny) * Double(imageSize.height)
        )
    }

    static func pixelRect(
        start: CGPoint,
        end: CGPoint,
        viewSize: CGSize,
        imageSize: CGSize
    ) -> PixelRect? {
        guard let a = pixelPoint(viewPoint: start, viewSize: viewSize, imageSize: imageSize),
              let b = pixelPoint(viewPoint: end, viewSize: viewSize, imageSize: imageSize)
        else { return nil }
        let rect = PixelRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: max(1, abs(b.x - a.x)),
            height: max(1, abs(b.y - a.y))
        )
        return rect.clamped(toWidth: Double(imageSize.width), height: Double(imageSize.height))
    }

    static func normalized(_ point: PixelPoint, imageSize: CGSize) -> CGPoint {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        return CGPoint(
            x: point.x / Double(imageSize.width),
            y: point.y / Double(imageSize.height)
        )
    }

    static func crosshairOffset(
        tap: PixelPoint,
        imageWidth: Double,
        imageHeight: Double
    ) -> (offsetX: Double, offsetY: Double) {
        (
            tap.x - imageWidth / 2,
            tap.y - imageHeight / 2
        )
    }
}
