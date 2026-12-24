import CoreVideo
import Foundation

struct RedShoulderLEDCandidate: Equatable, Sendable {
    var ledBox: PixelRect
    var enemyBox: PixelRect
    var center: PixelPoint
    var confidence: Double
}

/// Detects CODM's bright glowing red enemy shoulder markers and expands them into body boxes.
/// Compact high-saturation red clusters with a bright core; circular bullseye rings are rejected.
struct CODMRedShoulderLEDDetector: Sendable {
    var bullseyeDetector = TrainingRangeBullseyeDetector()

    func detect(in frame: PixelFrame) -> [RedShoulderLEDCandidate] {
        let bullseyes = bullseyeDetector.detect(in: frame)
        return PixelBufferFactory.withReadableBGRA(frame.buffer) { pixels, width, height, bytesPerRow in
            detect(
                pixels: pixels,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow,
                bullseyes: bullseyes
            )
        } ?? []
    }

    func detect(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        bullseyes: [BullseyeCandidate]
    ) -> [RedShoulderLEDCandidate] {
        let stride = PixelScan.downsampleStride(width: width, height: height)
        let gridW = max(1, width / stride)
        let gridH = max(1, height / stride)
        var mask = [UInt8](repeating: 0, count: gridW * gridH)
        var cores = [UInt8](repeating: 0, count: gridW * gridH)

        for gy in 0..<gridH {
            let y = min(height - 1, gy * stride)
            for gx in 0..<gridW {
                let x = min(width - 1, gx * stride)
                let pixel = PixelScan.rgb(pixels: pixels, x: x, y: y, bytesPerRow: bytesPerRow)
                if pixel.isSaturatedRed {
                    mask[gy * gridW + gx] = 1
                }
                if pixel.isBrightRedCore {
                    cores[gy * gridW + gx] = 1
                }
            }
        }

        let blobs = PixelScan.connectedBlobs(
            mask: mask,
            width: gridW,
            height: gridH,
            brightCore: cores,
            minimumCount: 3
        )

        var leds: [RedShoulderLEDCandidate] = []
        for blob in blobs {
            let imageW = Double(blob.width * stride)
            let imageH = Double(blob.height * stride)
            let area = imageW * imageH
            guard area >= 9, area <= Double(width * height) * 0.012 else { continue }
            guard blob.aspectRatio <= 2.4 else { continue }
            guard blob.brightCoreCount >= 1 else { continue }
            guard blob.fillRatio >= 0.28 else { continue }

            let imageX = (blob.centerX + 0.5) * Double(stride)
            let imageY = (blob.centerY + 0.5) * Double(stride)
            if PixelScan.isHUDCorner(x: imageX, y: imageY, width: Double(width), height: Double(height)) {
                continue
            }

            let ledCenter = PixelPoint(x: imageX, y: imageY)
            if bullseyes.contains(where: { $0.center.distance(to: ledCenter) <= max($0.boundingBox.width, $0.boundingBox.height) * 0.55 }) {
                continue
            }

            let torso = torsoContextScore(
                pixels: pixels,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow,
                center: ledCenter,
                ledSize: max(imageW, imageH)
            )
            guard torso >= 0.18 else { continue }

            let ledBox = PixelRect(
                x: Double(blob.minX * stride),
                y: Double(blob.minY * stride),
                width: max(imageW, 3),
                height: max(imageH, 3)
            ).clamped(toWidth: Double(width), height: Double(height))

            let bodyWidth = max(imageW * 6.5, 18)
            let bodyHeight = max(imageH * 11.0, 28)
            let enemyBox = PixelRect(
                x: imageX - bodyWidth / 2,
                y: imageY - bodyHeight * 0.18,
                width: bodyWidth,
                height: bodyHeight
            ).clamped(toWidth: Double(width), height: Double(height))

            let confidence = min(1, 0.40 + 0.35 * torso + 0.25 * min(1, Double(blob.brightCoreCount) / 4))
            leds.append(
                RedShoulderLEDCandidate(
                    ledBox: ledBox,
                    enemyBox: enemyBox,
                    center: PixelPoint(x: enemyBox.center.x, y: enemyBox.center.y),
                    confidence: confidence
                )
            )
        }

        return pairShoulders(leds, imageWidth: Double(width), imageHeight: Double(height))
    }

    private func torsoContextScore(
        pixels: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        center: PixelPoint,
        ledSize: Double
    ) -> Double {
        let reach = max(6, Int((ledSize * 3.2).rounded()))
        var dark = 0
        var total = 0
        let cx = Int(center.x.rounded())
        let cy = Int(center.y.rounded())
        for dy in 1...reach {
            for dx in -reach / 2...reach / 2 {
                let x = cx + dx
                let y = cy + dy
                guard x >= 0, y >= 0, x < width, y < height else { continue }
                total += 1
                let pixel = PixelScan.rgb(pixels: pixels, x: x, y: y, bytesPerRow: bytesPerRow)
                if pixel.luminance < 95, !pixel.isSaturatedRed {
                    dark += 1
                }
            }
        }
        guard total > 0 else { return 0 }
        return Double(dark) / Double(total)
    }

    private func pairShoulders(
        _ leds: [RedShoulderLEDCandidate],
        imageWidth: Double,
        imageHeight: Double
    ) -> [RedShoulderLEDCandidate] {
        var used = Set<Int>()
        var paired: [RedShoulderLEDCandidate] = []
        for i in 0..<leds.count {
            guard !used.contains(i) else { continue }
            var partner: Int?
            var bestDistance = Double.greatestFiniteMagnitude
            for j in (i + 1)..<leds.count {
                guard !used.contains(j) else { continue }
                let dx = abs(leds[i].ledBox.center.x - leds[j].ledBox.center.x)
                let dy = abs(leds[i].ledBox.center.y - leds[j].ledBox.center.y)
                let distance = hypot(dx, dy)
                if dy <= max(leds[i].ledBox.height, leds[j].ledBox.height) * 2.2,
                   dx >= 6,
                   dx <= max(28, leds[i].enemyBox.width * 0.9),
                   distance < bestDistance {
                    bestDistance = distance
                    partner = j
                }
            }
            used.insert(i)
            if let partner {
                used.insert(partner)
                let left = leds[i].ledBox.center.x <= leds[partner].ledBox.center.x ? leds[i] : leds[partner]
                let right = left.ledBox.center.x == leds[i].ledBox.center.x ? leds[partner] : leds[i]
                let minX = min(left.enemyBox.x, right.enemyBox.x)
                let minY = min(left.enemyBox.y, right.enemyBox.y)
                let maxX = max(left.enemyBox.x + left.enemyBox.width, right.enemyBox.x + right.enemyBox.width)
                let maxY = max(left.enemyBox.y + left.enemyBox.height, right.enemyBox.y + right.enemyBox.height)
                let box = PixelRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                    .clamped(toWidth: imageWidth, height: imageHeight)
                paired.append(
                    RedShoulderLEDCandidate(
                        ledBox: left.ledBox,
                        enemyBox: box,
                        center: box.center,
                        confidence: max(left.confidence, right.confidence)
                    )
                )
            } else {
                paired.append(leds[i])
            }
        }
        return paired
    }
}
