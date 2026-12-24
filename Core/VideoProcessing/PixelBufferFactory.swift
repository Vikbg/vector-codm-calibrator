import CoreVideo
import Foundation

enum PixelBufferFactory {
    struct BGRA: Equatable, Sendable {
        var b: UInt8
        var g: UInt8
        var r: UInt8
        var a: UInt8

        static let black = BGRA(b: 0, g: 0, r: 0, a: 255)
        static let white = BGRA(b: 255, g: 255, r: 255, a: 255)
        static let darkGray = BGRA(b: 28, g: 28, r: 28, a: 255)
        static let targetMagenta = BGRA(b: 220, g: 40, r: 220, a: 255)
        static let crosshairGreen = BGRA(b: 80, g: 255, r: 80, a: 255)
    }

    static func solid(width: Int, height: Int, color: BGRA) -> CVPixelBuffer? {
        guard let buffer = PixelBufferCopy.makeBGRA(width: width, height: height) else { return nil }
        fill(buffer, color: color)
        return buffer
    }

    static func fill(_ buffer: CVPixelBuffer, color: BGRA) {
        withWritableBGRA(buffer) { pixels, width, height, bytesPerRow in
            for y in 0..<height {
                for x in 0..<width {
                    write(color, to: pixels, x: x, y: y, bytesPerRow: bytesPerRow)
                }
            }
        }
    }

    static func fillRect(_ buffer: CVPixelBuffer, rect: PixelRect, color: BGRA) {
        withWritableBGRA(buffer) { pixels, width, height, bytesPerRow in
            let minX = max(0, Int(rect.x.rounded(.down)))
            let minY = max(0, Int(rect.y.rounded(.down)))
            let maxX = min(width - 1, Int((rect.x + rect.width).rounded(.up)))
            let maxY = min(height - 1, Int((rect.y + rect.height).rounded(.up)))
            guard minX <= maxX, minY <= maxY else { return }
            for y in minY...maxY {
                for x in minX...maxX {
                    write(color, to: pixels, x: x, y: y, bytesPerRow: bytesPerRow)
                }
            }
        }
    }

    static func fillCircle(_ buffer: CVPixelBuffer, center: PixelPoint, radius: Double, color: BGRA) {
        withWritableBGRA(buffer) { pixels, width, height, bytesPerRow in
            let cx = center.x
            let cy = center.y
            let r2 = radius * radius
            let minX = max(0, Int((cx - radius).rounded(.down)))
            let maxX = min(width - 1, Int((cx + radius).rounded(.up)))
            let minY = max(0, Int((cy - radius).rounded(.down)))
            let maxY = min(height - 1, Int((cy + radius).rounded(.up)))
            guard minX <= maxX, minY <= maxY else { return }
            for y in minY...maxY {
                for x in minX...maxX {
                    let dx = Double(x) - cx
                    let dy = Double(y) - cy
                    if dx * dx + dy * dy <= r2 {
                        write(color, to: pixels, x: x, y: y, bytesPerRow: bytesPerRow)
                    }
                }
            }
        }
    }

    static func drawCrosshair(_ buffer: CVPixelBuffer, center: PixelPoint, arm: Int = 10, color: BGRA = .crosshairGreen) {
        withWritableBGRA(buffer) { pixels, width, height, bytesPerRow in
            let cx = Int(center.x.rounded())
            let cy = Int(center.y.rounded())
            for delta in -arm...arm {
                let hx = cx + delta
                let vy = cy + delta
                if hx >= 0, hx < width, cy >= 0, cy < height {
                    write(color, to: pixels, x: hx, y: cy, bytesPerRow: bytesPerRow)
                }
                if vy >= 0, vy < height, cx >= 0, cx < width {
                    write(color, to: pixels, x: cx, y: vy, bytesPerRow: bytesPerRow)
                }
            }
        }
    }

    static func shiftedCopy(of source: CVPixelBuffer, dx: Int, dy: Int, fill: BGRA = .darkGray) -> CVPixelBuffer? {
        let width = CVPixelBufferGetWidth(source)
        let height = CVPixelBufferGetHeight(source)
        guard let destination = solid(width: width, height: height, color: fill) else { return nil }

        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(destination, [])
        defer {
            CVPixelBufferUnlockBaseAddress(destination, [])
            CVPixelBufferUnlockBaseAddress(source, .readOnly)
        }

        guard let srcBase = CVPixelBufferGetBaseAddress(source),
              let dstBase = CVPixelBufferGetBaseAddress(destination)
        else { return nil }

        let srcBytesPerRow = CVPixelBufferGetBytesPerRow(source)
        let dstBytesPerRow = CVPixelBufferGetBytesPerRow(destination)

        for y in 0..<height {
            let sourceY = y - dy
            guard sourceY >= 0, sourceY < height else { continue }
            for x in 0..<width {
                let sourceX = x - dx
                guard sourceX >= 0, sourceX < width else { continue }
                let src = srcBase.advanced(by: sourceY * srcBytesPerRow + sourceX * 4)
                let dst = dstBase.advanced(by: y * dstBytesPerRow + x * 4)
                memcpy(dst, src, 4)
            }
        }
        return destination
    }

    static func luminance(of buffer: CVPixelBuffer, x: Int, y: Int) -> Double {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return 0 }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let pixel = base.advanced(by: y * bytesPerRow + x * 4).assumingMemoryBound(to: UInt8.self)
        let b = Double(pixel[0])
        let g = Double(pixel[1])
        let r = Double(pixel[2])
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    static func withReadableBGRA<T>(
        _ buffer: CVPixelBuffer,
        _ body: (UnsafePointer<UInt8>, Int, Int, Int) -> T
    ) -> T? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        return body(
            UnsafePointer(base.assumingMemoryBound(to: UInt8.self)),
            CVPixelBufferGetWidth(buffer),
            CVPixelBufferGetHeight(buffer),
            CVPixelBufferGetBytesPerRow(buffer)
        )
    }

    private static func withWritableBGRA(
        _ buffer: CVPixelBuffer,
        _ body: (UnsafeMutablePointer<UInt8>, Int, Int, Int) -> Void
    ) {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        body(
            base.assumingMemoryBound(to: UInt8.self),
            CVPixelBufferGetWidth(buffer),
            CVPixelBufferGetHeight(buffer),
            CVPixelBufferGetBytesPerRow(buffer)
        )
    }

    private static func write(
        _ color: BGRA,
        to pixels: UnsafeMutablePointer<UInt8>,
        x: Int,
        y: Int,
        bytesPerRow: Int
    ) {
        let offset = y * bytesPerRow + x * 4
        pixels[offset] = color.b
        pixels[offset + 1] = color.g
        pixels[offset + 2] = color.r
        pixels[offset + 3] = color.a
    }
}
