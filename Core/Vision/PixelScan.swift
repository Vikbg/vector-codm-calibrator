import CoreVideo
import Foundation

struct RGBPixel: Equatable, Sendable {
    var r: Int
    var g: Int
    var b: Int

    var luminance: Double {
        0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
    }

    var maxChannel: Int { max(r, max(g, b)) }
    var minChannel: Int { min(r, min(g, b)) }

    var saturation: Double {
        let maxC = Double(maxChannel)
        guard maxC > 1 else { return 0 }
        return Double(maxChannel - minChannel) / maxC
    }

    var isSaturatedRed: Bool {
        r >= 140 && r > g + 36 && r > b + 36 && saturation >= 0.38
    }

    var isBrightRedCore: Bool {
        r >= 200 && g <= 130 && b <= 130 && saturation >= 0.45
    }

    var isNearWhite: Bool {
        r >= 175 && g >= 175 && b >= 175 && abs(r - g) < 40 && abs(r - b) < 40
    }
}

struct ConnectedBlob: Equatable, Sendable {
    var minX: Int
    var minY: Int
    var maxX: Int
    var maxY: Int
    var count: Int
    var sumX: Int
    var sumY: Int
    var brightCoreCount: Int

    var width: Int { maxX - minX + 1 }
    var height: Int { maxY - minY + 1 }
    var centerX: Double { Double(sumX) / Double(max(count, 1)) }
    var centerY: Double { Double(sumY) / Double(max(count, 1)) }

    var aspectRatio: Double {
        let w = Double(max(width, 1))
        let h = Double(max(height, 1))
        return max(w, h) / min(w, h)
    }

    var fillRatio: Double {
        Double(count) / Double(max(width * height, 1))
    }
}

/// Shared BGRA scanning helpers for the deterministic CODM CV pipeline.
enum PixelScan {
    static func rgb(
        pixels: UnsafePointer<UInt8>,
        x: Int,
        y: Int,
        bytesPerRow: Int
    ) -> RGBPixel {
        let offset = y * bytesPerRow + x * 4
        return RGBPixel(
            r: Int(pixels[offset + 2]),
            g: Int(pixels[offset + 1]),
            b: Int(pixels[offset])
        )
    }

    static func downsampleStride(width: Int, height: Int, maxSide: Int = 320) -> Int {
        let longest = max(width, height)
        guard longest > maxSide else { return 1 }
        return max(1, Int((Double(longest) / Double(maxSide)).rounded(.up)))
    }

    static func connectedBlobs(
        mask: [UInt8],
        width: Int,
        height: Int,
        brightCore: [UInt8]? = nil,
        minimumCount: Int = 6
    ) -> [ConnectedBlob] {
        guard width > 0, height > 0, mask.count == width * height else { return [] }
        var visited = [UInt8](repeating: 0, count: mask.count)
        var blobs: [ConnectedBlob] = []
        var stack: [Int] = []
        stack.reserveCapacity(256)

        for start in 0..<mask.count {
            guard mask[start] != 0, visited[start] == 0 else { continue }
            var blob = ConnectedBlob(
                minX: width,
                minY: height,
                maxX: -1,
                maxY: -1,
                count: 0,
                sumX: 0,
                sumY: 0,
                brightCoreCount: 0
            )
            stack.removeAll(keepingCapacity: true)
            stack.append(start)
            visited[start] = 1

            while let index = stack.popLast() {
                let x = index % width
                let y = index / width
                blob.minX = min(blob.minX, x)
                blob.minY = min(blob.minY, y)
                blob.maxX = max(blob.maxX, x)
                blob.maxY = max(blob.maxY, y)
                blob.count += 1
                blob.sumX += x
                blob.sumY += y
                if let brightCore, brightCore[index] != 0 {
                    blob.brightCoreCount += 1
                }

                let neighbors = [index - 1, index + 1, index - width, index + width]
                for neighbor in neighbors {
                    guard neighbor >= 0, neighbor < mask.count else { continue }
                    let nx = neighbor % width
                    if abs(nx - x) + abs((neighbor / width) - y) != 1 { continue }
                    if mask[neighbor] == 0 || visited[neighbor] != 0 { continue }
                    visited[neighbor] = 1
                    stack.append(neighbor)
                }
            }

            if blob.count >= minimumCount {
                blobs.append(blob)
            }
        }
        return blobs
    }

    static func isHUDCorner(x: Double, y: Double, width: Double, height: Double) -> Bool {
        let nx = x / max(width, 1)
        let ny = y / max(height, 1)
        let leftButtons = nx < 0.22 && ny < 0.38
        let rightButtons = nx > 0.78 && ny < 0.42
        let bottomChrome = ny > 0.90
        return leftButtons || rightButtons || bottomChrome
    }
}
