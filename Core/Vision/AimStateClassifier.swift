import CoreVideo
import Foundation

/// Classifies a CODM frame as hipfire, ADS, or sniper scope from on-screen optics.
/// Sniper scope is recognized by a circular dark/metallic vignette around the reticle.
struct AimStateClassifier: Sendable {
    func classify(in frame: PixelFrame) -> AimStateObservation {
        PixelBufferFactory.withReadableBGRA(frame.buffer) { pixels, width, height, bytesPerRow in
            classify(pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow)
        } ?? AimStateObservation(state: .unknown, confidence: 0, method: "unreadable-buffer")
    }

    func classify(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) -> AimStateObservation {
        let sniper = sniperScopeScore(pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow)
        if sniper >= 0.58 {
            return AimStateObservation(state: .sniperScope, confidence: sniper, method: "circular-scope-vignette")
        }

        let ads = adsScore(pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow)
        if ads >= 0.52 {
            return AimStateObservation(state: .ads, confidence: ads, method: "centered-optic-mass")
        }

        let hipfireConfidence = max(0.35, 1 - max(sniper, ads))
        return AimStateObservation(state: .hipfire, confidence: hipfireConfidence, method: "open-hipfire-view")
    }

    private func sniperScopeScore(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) -> Double {
        let cx = Double(width) / 2
        let cy = Double(height) / 2
        let minSide = Double(min(width, height))
        let innerR = minSide * 0.28
        let ringR = minSide * 0.40
        let outerR = minSide * 0.48

        let center = meanLuminance(pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow, cx: cx, cy: cy, radius: innerR)
        let ring = meanLuminance(pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow, cx: cx, cy: cy, radius: ringR, ringWidth: minSide * 0.035)
        let corners = cornerLuminance(pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow)
        let outside = meanAnnulus(pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow, cx: cx, cy: cy, inner: outerR, outer: minSide * 0.62)

        // Relative contrast, not absolute /255: a mid-gray scope interior still
        // counts as a vignette when the corners and outer annulus are dark.
        let vignette = relativeDrop(brighter: center, darker: corners)
        let circularDrop = relativeDrop(brighter: center, darker: outside)
        let metallicRing = relativeDrop(brighter: ring, darker: outside)
        let cornerDark = corners < 70 ? 1.0 : max(0, 1 - corners / 140)

        return max(0, min(1, 0.38 * vignette + 0.27 * circularDrop + 0.20 * metallicRing + 0.15 * cornerDark))
    }

    private func relativeDrop(brighter: Double, darker: Double) -> Double {
        let span = max(brighter, 1)
        return max(0, min(1, (brighter - darker) / span))
    }

    private func adsScore(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) -> Double {
        let centerMass = regionActivity(
            pixels: pixels,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow,
            x0: Int(Double(width) * 0.32),
            y0: Int(Double(height) * 0.42),
            x1: Int(Double(width) * 0.68),
            y1: Int(Double(height) * 0.92)
        )
        let rightMass = regionActivity(
            pixels: pixels,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow,
            x0: Int(Double(width) * 0.62),
            y0: Int(Double(height) * 0.48),
            x1: width - 1,
            y1: Int(Double(height) * 0.96)
        )
        let centered = max(0, centerMass - rightMass * 0.65)
        return max(0, min(1, centered * 1.35 + centerMass * 0.25))
    }

    private func meanLuminance(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        cx: Double,
        cy: Double,
        radius: Double,
        ringWidth: Double = 0
    ) -> Double {
        var sum = 0.0
        var count = 0.0
        let step = max(2, min(width, height) / 80)
        let minX = max(0, Int(cx - radius - ringWidth))
        let maxX = min(width - 1, Int(cx + radius + ringWidth))
        let minY = max(0, Int(cy - radius - ringWidth))
        let maxY = min(height - 1, Int(cy + radius + ringWidth))
        var y = minY
        while y <= maxY {
            var x = minX
            while x <= maxX {
                let d = hypot(Double(x) - cx, Double(y) - cy)
                let inside: Bool
                if ringWidth > 0 {
                    inside = abs(d - radius) <= ringWidth
                } else {
                    inside = d <= radius
                }
                if inside {
                    sum += PixelScan.rgb(pixels: pixels, x: x, y: y, bytesPerRow: bytesPerRow).luminance
                    count += 1
                }
                x += step
            }
            y += step
        }
        return count > 0 ? sum / count : 0
    }

    private func meanAnnulus(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        cx: Double,
        cy: Double,
        inner: Double,
        outer: Double
    ) -> Double {
        var sum = 0.0
        var count = 0.0
        let step = max(2, min(width, height) / 80)
        var y = 0
        while y < height {
            var x = 0
            while x < width {
                let d = hypot(Double(x) - cx, Double(y) - cy)
                if d >= inner, d <= outer {
                    sum += PixelScan.rgb(pixels: pixels, x: x, y: y, bytesPerRow: bytesPerRow).luminance
                    count += 1
                }
                x += step
            }
            y += step
        }
        return count > 0 ? sum / count : 0
    }

    private func cornerLuminance(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) -> Double {
        let bandX = max(2, width / 12)
        let bandY = max(2, height / 12)
        var sum = 0.0
        var count = 0.0
        let corners = [
            (0, 0),
            (width - bandX, 0),
            (0, height - bandY),
            (width - bandX, height - bandY)
        ]
        for (ox, oy) in corners {
            for y in oy..<min(height, oy + bandY) {
                for x in ox..<min(width, ox + bandX) {
                    sum += PixelScan.rgb(pixels: pixels, x: x, y: y, bytesPerRow: bytesPerRow).luminance
                    count += 1
                }
            }
        }
        return count > 0 ? sum / count : 0
    }

    private func regionActivity(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        x0: Int,
        y0: Int,
        x1: Int,
        y1: Int
    ) -> Double {
        let minX = max(1, min(x0, width - 2))
        let maxX = max(minX + 1, min(x1, width - 2))
        let minY = max(1, min(y0, height - 2))
        let maxY = max(minY + 1, min(y1, height - 2))
        var edges = 0.0
        var count = 0.0
        let step = 2
        var y = minY
        while y <= maxY {
            var x = minX
            while x <= maxX {
                let c = PixelScan.rgb(pixels: pixels, x: x, y: y, bytesPerRow: bytesPerRow).luminance
                let r = PixelScan.rgb(pixels: pixels, x: x + 1, y: y, bytesPerRow: bytesPerRow).luminance
                let d = PixelScan.rgb(pixels: pixels, x: x, y: y + 1, bytesPerRow: bytesPerRow).luminance
                edges += min(1, (abs(c - r) + abs(c - d)) / 80)
                count += 1
                x += step
            }
            y += step
        }
        return count > 0 ? edges / count : 0
    }
}
