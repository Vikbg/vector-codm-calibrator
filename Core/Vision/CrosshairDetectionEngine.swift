import CoreVideo
import Foundation

struct CrosshairCalibration: Equatable, Sendable, Codable {
    /// Manual offset from the geometric image center, in pixels.
    var offsetX: Double = 0
    var offsetY: Double = 0
    var searchRadius: Double = 48
    var preferAutomaticDetection: Bool = true
}

struct CrosshairObservation: Equatable, Sendable {
    var position: PixelPoint
    var confidence: Double
    var usedManualFallback: Bool
    var method: String
}

/// Locates the reticle without assuming the image center is the aim point.
final class CrosshairDetectionEngine: @unchecked Sendable {
    var calibration = CrosshairCalibration()

    func detect(in frame: PixelFrame) -> CrosshairObservation {
        let fallback = calibratedFallback(width: frame.width, height: frame.height)
        guard calibration.preferAutomaticDetection else {
            return CrosshairObservation(
                position: fallback,
                confidence: 0.55,
                usedManualFallback: true,
                method: "manual-offset"
            )
        }

        if let automatic = detectCrosshair(in: frame.buffer, around: fallback) {
            return automatic
        }

        return CrosshairObservation(
            position: fallback,
            confidence: 0.25,
            usedManualFallback: true,
            method: "calibrated-fallback"
        )
    }

    func calibratedFallback(width: Int, height: Int) -> PixelPoint {
        PixelPoint(
            x: Double(width) / 2 + calibration.offsetX,
            y: Double(height) / 2 + calibration.offsetY
        )
    }

    private func detectCrosshair(in buffer: CVPixelBuffer, around expected: PixelPoint) -> CrosshairObservation? {
        PixelBufferFactory.withReadableBGRA(buffer) { pixels, width, height, bytesPerRow in
            let radius = Int(calibration.searchRadius.rounded())
            let minX = max(2, Int(expected.x.rounded()) - radius)
            let maxX = min(width - 3, Int(expected.x.rounded()) + radius)
            let minY = max(2, Int(expected.y.rounded()) - radius)
            let maxY = min(height - 3, Int(expected.y.rounded()) + radius)
            guard minX < maxX, minY < maxY else { return nil }

            var bestScore = 0.0
            var bestPoint = expected

            for y in minY...maxY {
                for x in minX...maxX {
                    let score = crosshairScore(
                        pixels: pixels,
                        x: x,
                        y: y,
                        width: width,
                        height: height,
                        bytesPerRow: bytesPerRow
                    )
                    if score > bestScore {
                        bestScore = score
                        bestPoint = PixelPoint(x: Double(x), y: Double(y))
                    }
                }
            }

            guard bestScore >= 0.42 else { return nil }
            return CrosshairObservation(
                position: bestPoint,
                confidence: min(1, bestScore),
                usedManualFallback: false,
                method: "local-contrast-cross"
            )
        } ?? nil
    }

    private func crosshairScore(
        pixels: UnsafePointer<UInt8>,
        x: Int,
        y: Int,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) -> Double {
        let center = luminance(pixels, x: x, y: y, bytesPerRow: bytesPerRow)
        let arm = 6
        var horizontal = 0.0
        var vertical = 0.0
        var surround = 0.0
        var surroundCount = 0.0

        for delta in 1...arm {
            horizontal += luminance(pixels, x: x + delta, y: y, bytesPerRow: bytesPerRow)
            horizontal += luminance(pixels, x: x - delta, y: y, bytesPerRow: bytesPerRow)
            vertical += luminance(pixels, x: x, y: y + delta, bytesPerRow: bytesPerRow)
            vertical += luminance(pixels, x: x, y: y - delta, bytesPerRow: bytesPerRow)
        }
        horizontal /= Double(arm * 2)
        vertical /= Double(arm * 2)

        for dy in [-arm, arm] {
            for dx in [-arm, arm] {
                let sx = x + dx
                let sy = y + dy
                if sx >= 0, sy >= 0, sx < width, sy < height {
                    surround += luminance(pixels, x: sx, y: sy, bytesPerRow: bytesPerRow)
                    surroundCount += 1
                }
            }
        }
        surround = surroundCount > 0 ? surround / surroundCount : center

        let armBrightness = (horizontal + vertical) / 2
        let contrast = (armBrightness - surround) / 255
        let centerBoost = (center - surround) / 255
        return max(0, 0.7 * contrast + 0.3 * centerBoost)
    }

    private func luminance(_ pixels: UnsafePointer<UInt8>, x: Int, y: Int, bytesPerRow: Int) -> Double {
        let offset = y * bytesPerRow + x * 4
        let b = Double(pixels[offset])
        let g = Double(pixels[offset + 1])
        let r = Double(pixels[offset + 2])
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
}
