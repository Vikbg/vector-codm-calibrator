import CoreVideo
import Foundation

/// Classifies a CODM frame as hipfire, ADS, or sniper scope from on-screen optics.
/// Real CODM sniper scopes show a centered gold/metallic circular ring; the HUD
/// can remain visible in the corners, so classification cannot rely on black corners alone.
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
        if sniper >= 0.56 {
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
        let ring = bestGoldRing(
            pixels: pixels,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow,
            cx: cx,
            cy: cy,
            minSide: minSide
        )

        let innerR = max(8, ring.radius * 0.62)
        let outerR = min(minSide * 0.62, ring.radius * 1.18)
        let center = meanDisk(
            pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow,
            cx: cx, cy: cy, radius: innerR
        )
        let outside = meanAnnulus(
            pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow,
            cx: cx, cy: cy, inner: outerR, outer: min(minSide * 0.72, outerR + minSide * 0.12)
        )
        let corners = cornerLuminance(pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow)

        let vignette = relativeDrop(brighter: center, darker: corners)
        let circularDrop = relativeDrop(brighter: max(center, ring.luminance), darker: outside)
        let cornerDark = corners < 70 ? 1.0 : max(0, 1 - corners / 140)
        let gold = ring.score

        // Gold circular housing is the real CODM cue. Dark vignette still supports
        // synthetic black-corner scopes and heavily vignetted optics.
        let score = 0.46 * gold + 0.22 * vignette + 0.18 * circularDrop + 0.14 * cornerDark
        if gold >= 0.42, ring.symmetry >= 0.45 {
            return max(score, 0.62 + 0.3 * gold)
        }
        return max(0, min(1, score))
    }

    private func bestGoldRing(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        cx: Double,
        cy: Double,
        minSide: Double
    ) -> (score: Double, radius: Double, luminance: Double, symmetry: Double) {
        var bestScore = 0.0
        var bestRadius = minSide * 0.40
        var bestLuma = 0.0
        var bestSymmetry = 0.0
        let samples = 32
        var radius = minSide * 0.30
        let step = max(2.0, minSide * 0.025)

        while radius <= minSide * 0.48 {
            var gold = 0
            var lumaSum = 0.0
            var valid = 0
            var symmetric = 0
            var compared = 0
            for index in 0..<samples {
                let angle = (Double(index) / Double(samples)) * 2 * Double.pi
                guard let pixel = sample(
                    pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow,
                    x: cx + cos(angle) * radius, y: cy + sin(angle) * radius
                ) else { continue }
                valid += 1
                lumaSum += pixel.luminance
                let isRing = isGoldOrMetallic(pixel)
                if isRing { gold += 1 }

                if let opposite = sample(
                    pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow,
                    x: cx + cos(angle + .pi) * radius, y: cy + sin(angle + .pi) * radius
                ) {
                    compared += 1
                    if isRing == isGoldOrMetallic(opposite) { symmetric += 1 }
                }
            }
            if valid >= samples / 2 {
                let fraction = Double(gold) / Double(valid)
                let symmetry = compared > 0 ? Double(symmetric) / Double(compared) : 0
                let score = 0.75 * fraction + 0.25 * symmetry
                if score > bestScore {
                    bestScore = score
                    bestRadius = radius
                    bestLuma = lumaSum / Double(valid)
                    bestSymmetry = symmetry
                }
            }
            radius += step
        }
        return (bestScore, bestRadius, bestLuma, bestSymmetry)
    }

    private func isGoldOrMetallic(_ pixel: RGBPixel) -> Bool {
        let gold = pixel.r >= 120 && pixel.g >= 78 && pixel.r > pixel.b + 24 && pixel.g > pixel.b + 8
        let metallic = pixel.luminance >= 145 && pixel.saturation <= 0.45
        return gold || metallic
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
            pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow,
            x0: Int(Double(width) * 0.32), y0: Int(Double(height) * 0.42),
            x1: Int(Double(width) * 0.68), y1: Int(Double(height) * 0.92)
        )
        let rightMass = regionActivity(
            pixels: pixels, width: width, height: height, bytesPerRow: bytesPerRow,
            x0: Int(Double(width) * 0.62), y0: Int(Double(height) * 0.48),
            x1: width - 1, y1: Int(Double(height) * 0.96)
        )
        let centered = max(0, centerMass - rightMass * 0.65)
        return max(0, min(1, centered * 1.35 + centerMass * 0.25))
    }

    private func meanDisk(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        cx: Double,
        cy: Double,
        radius: Double
    ) -> Double {
        var sum = 0.0
        var count = 0.0
        let step = max(3, min(width, height) / 48)
        let minX = max(0, Int(cx - radius))
        let maxX = min(width - 1, Int(cx + radius))
        let minY = max(0, Int(cy - radius))
        let maxY = min(height - 1, Int(cy + radius))
        var y = minY
        while y <= maxY {
            var x = minX
            while x <= maxX {
                if hypot(Double(x) - cx, Double(y) - cy) <= radius {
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
        let step = max(3, min(width, height) / 48)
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
        let bandX = max(2, width / 14)
        let bandY = max(2, height / 14)
        let step = max(2, min(bandX, bandY) / 3)
        var sum = 0.0
        var count = 0.0
        let corners = [
            (0, 0),
            (width - bandX, 0),
            (0, height - bandY),
            (width - bandX, height - bandY)
        ]
        for (ox, oy) in corners {
            var y = oy
            while y < min(height, oy + bandY) {
                var x = ox
                while x < min(width, ox + bandX) {
                    sum += PixelScan.rgb(pixels: pixels, x: x, y: y, bytesPerRow: bytesPerRow).luminance
                    count += 1
                    x += step
                }
                y += step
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
        let step = 3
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

    private func sample(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        x: Double,
        y: Double
    ) -> RGBPixel? {
        let ix = Int(x.rounded())
        let iy = Int(y.rounded())
        guard ix >= 0, iy >= 0, ix < width, iy < height else { return nil }
        return PixelScan.rgb(pixels: pixels, x: ix, y: iy, bytesPerRow: bytesPerRow)
    }
}
