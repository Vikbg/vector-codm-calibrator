import CoreVideo
import Foundation

struct BullseyeCandidate: Equatable, Sendable {
    var boundingBox: PixelRect
    var center: PixelPoint
    var confidence: Double
    var ringScore: Double
}

/// Detects CODM training-range concentric red-and-white circular targets.
/// Classical CV only: chromatic rings + circular symmetry. No neural weights.
struct TrainingRangeBullseyeDetector: Sendable {
    var minimumRingScore: Double = 0.42
    var maximumAspectRatio: Double = 1.55

    func detect(in frame: PixelFrame) -> [BullseyeCandidate] {
        PixelBufferFactory.withReadableBGRA(frame.buffer) { pixels, width, height, bytesPerRow in
            detect(
                pixels: pixels,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow
            )
        } ?? []
    }

    func detect(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) -> [BullseyeCandidate] {
        let stride = PixelScan.downsampleStride(width: width, height: height)
        let gridW = max(1, width / stride)
        let gridH = max(1, height / stride)
        var mask = [UInt8](repeating: 0, count: gridW * gridH)

        for gy in 0..<gridH {
            let y = min(height - 1, gy * stride)
            for gx in 0..<gridW {
                let x = min(width - 1, gx * stride)
                if PixelScan.rgb(pixels: pixels, x: x, y: y, bytesPerRow: bytesPerRow).isSaturatedRed {
                    mask[gy * gridW + gx] = 1
                }
            }
        }

        let blobs = PixelScan.connectedBlobs(mask: mask, width: gridW, height: gridH, minimumCount: 8)
        var candidates: [BullseyeCandidate] = []

        for blob in blobs {
            guard blob.aspectRatio <= maximumAspectRatio else { continue }
            let radius = 0.5 * Double(max(blob.width, blob.height))
            guard radius >= 4, radius <= Double(min(gridW, gridH)) * 0.42 else { continue }
            guard blob.fillRatio >= 0.12, blob.fillRatio <= 0.92 else { continue }

            let cx = blob.centerX
            let cy = blob.centerY
            let imageX = (cx + 0.5) * Double(stride)
            let imageY = (cy + 0.5) * Double(stride)
            if PixelScan.isHUDCorner(x: imageX, y: imageY, width: Double(width), height: Double(height)),
               radius < 10 {
                continue
            }

            let ring = ringScore(
                pixels: pixels,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow,
                centerX: imageX,
                centerY: imageY,
                radius: radius * Double(stride)
            )
            guard ring >= minimumRingScore else { continue }

            let box = PixelRect(
                x: Double(blob.minX * stride),
                y: Double(blob.minY * stride),
                width: Double(blob.width * stride),
                height: Double(blob.height * stride)
            ).clamped(toWidth: Double(width), height: Double(height))

            candidates.append(
                BullseyeCandidate(
                    boundingBox: box,
                    center: PixelPoint(x: imageX, y: imageY),
                    confidence: min(1, 0.45 + 0.55 * ring),
                    ringScore: ring
                )
            )
        }

        return nonMaximumSuppression(candidates)
    }

    private func ringScore(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        centerX: Double,
        centerY: Double,
        radius: Double
    ) -> Double {
        guard radius >= 4 else { return 0 }
        let samples = 24
        let radii: [Double] = [0.12, 0.28, 0.46, 0.64, 0.82, 0.98].map { $0 * radius }
        var ringVotes: [Double] = []

        for sampleRadius in radii {
            var red = 0
            var white = 0
            var valid = 0
            for index in 0..<samples {
                let angle = (Double(index) / Double(samples)) * 2 * Double.pi
                let x = Int((centerX + cos(angle) * sampleRadius).rounded())
                let y = Int((centerY + sin(angle) * sampleRadius).rounded())
                guard x >= 0, y >= 0, x < width, y < height else { continue }
                valid += 1
                let pixel = PixelScan.rgb(pixels: pixels, x: x, y: y, bytesPerRow: bytesPerRow)
                if pixel.isSaturatedRed { red += 1 }
                else if pixel.isNearWhite { white += 1 }
            }
            guard valid >= samples / 2 else {
                ringVotes.append(0)
                continue
            }
            let chromatic = Double(red + white) / Double(valid)
            ringVotes.append(chromatic)
        }

        guard ringVotes.count == radii.count else { return 0 }
        let chromaticMean = ringVotes.reduce(0, +) / Double(ringVotes.count)

        // Concentric targets alternate red/white as radius grows.
        var transitions = 0
        var previousKind = 0
        for sampleRadius in radii {
            var red = 0
            var white = 0
            var valid = 0
            for index in 0..<samples {
                let angle = (Double(index) / Double(samples)) * 2 * Double.pi
                let x = Int((centerX + cos(angle) * sampleRadius).rounded())
                let y = Int((centerY + sin(angle) * sampleRadius).rounded())
                guard x >= 0, y >= 0, x < width, y < height else { continue }
                valid += 1
                let pixel = PixelScan.rgb(pixels: pixels, x: x, y: y, bytesPerRow: bytesPerRow)
                if pixel.isSaturatedRed { red += 1 }
                else if pixel.isNearWhite { white += 1 }
            }
            let kind: Int
            if valid == 0 {
                kind = 0
            } else if red >= white && red * 2 >= valid {
                kind = 1
            } else if white > red && white * 2 >= valid {
                kind = 2
            } else {
                kind = 0
            }
            if previousKind != 0, kind != 0, kind != previousKind {
                transitions += 1
            }
            if kind != 0 { previousKind = kind }
        }

        let transitionScore = min(1, Double(transitions) / 3.0)
        let symmetry = circularSymmetry(
            pixels: pixels,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow,
            centerX: centerX,
            centerY: centerY,
            radius: radius
        )
        return max(0, min(1, 0.45 * chromaticMean + 0.30 * transitionScore + 0.25 * symmetry))
    }

    private func circularSymmetry(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        centerX: Double,
        centerY: Double,
        radius: Double
    ) -> Double {
        let samples = 16
        var matches = 0
        var compared = 0
        for index in 0..<samples {
            let angle = (Double(index) / Double(samples)) * 2 * Double.pi
            let x1 = Int((centerX + cos(angle) * radius * 0.7).rounded())
            let y1 = Int((centerY + sin(angle) * radius * 0.7).rounded())
            let x2 = Int((centerX + cos(angle + .pi) * radius * 0.7).rounded())
            let y2 = Int((centerY + sin(angle + .pi) * radius * 0.7).rounded())
            guard x1 >= 0, y1 >= 0, x1 < width, y1 < height,
                  x2 >= 0, y2 >= 0, x2 < width, y2 < height
            else { continue }
            compared += 1
            let a = PixelScan.rgb(pixels: pixels, x: x1, y: y1, bytesPerRow: bytesPerRow)
            let b = PixelScan.rgb(pixels: pixels, x: x2, y: y2, bytesPerRow: bytesPerRow)
            let sameClass = (a.isSaturatedRed && b.isSaturatedRed) || (a.isNearWhite && b.isNearWhite)
            if sameClass { matches += 1 }
        }
        guard compared > 0 else { return 0 }
        return Double(matches) / Double(compared)
    }

    private func nonMaximumSuppression(_ candidates: [BullseyeCandidate]) -> [BullseyeCandidate] {
        let sorted = candidates.sorted { $0.confidence > $1.confidence }
        var kept: [BullseyeCandidate] = []
        for candidate in sorted {
            let overlaps = kept.contains { existing in
                existing.center.distance(to: candidate.center) < max(existing.boundingBox.width, candidate.boundingBox.width) * 0.45
            }
            if !overlaps {
                kept.append(candidate)
            }
        }
        return kept
    }
}
