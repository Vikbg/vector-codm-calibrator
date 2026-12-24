import CoreVideo
import Foundation
@testable import VECTOR

enum SyntheticSequenceFactory {
    static func frame(
        width: Int = 160,
        height: Int = 90,
        timestamp: TimeInterval,
        targetCenter: PixelPoint,
        crosshair: PixelPoint,
        backgroundShift: Int = 0
    ) -> PixelFrame {
        let buffer = PixelBufferFactory.solid(width: width, height: height, color: .darkGray)!
        // Interior checker so block matching is not ambiguous on a flat gray field.
        for tileY in Swift.stride(from: 16, to: height - 16, by: 8) {
            for tileX in Swift.stride(from: 16, to: width - 16, by: 8) {
                let shade: UInt8 = ((tileX + tileY + backgroundShift) / 8).isMultiple(of: 2) ? 46 : 72
                PixelBufferFactory.fillRect(
                    buffer,
                    rect: PixelRect(x: Double(tileX + backgroundShift), y: Double(tileY), width: 8, height: 8),
                    color: PixelBufferFactory.BGRA(b: shade, g: shade, r: shade, a: 255)
                )
            }
        }
        PixelBufferFactory.fillRect(buffer, rect: PixelRect(x: 12 + Double(backgroundShift), y: 10, width: 10, height: 10), color: .white)
        PixelBufferFactory.fillRect(buffer, rect: PixelRect(x: 130 + Double(backgroundShift), y: 70, width: 12, height: 8), color: PixelBufferFactory.BGRA(b: 180, g: 180, r: 40, a: 255))
        PixelBufferFactory.fillRect(
            buffer,
            rect: PixelRect(x: targetCenter.x - 6, y: targetCenter.y - 6, width: 12, height: 12),
            color: .targetMagenta
        )
        PixelBufferFactory.drawCrosshair(buffer, center: crosshair)
        return PixelFrame(buffer: buffer, timestamp: timestamp, source: .synthetic)!
    }

    static func horizontalTracking(count: Int = 24, lagFrames: Int = 2, dt: TimeInterval = 1.0 / 30.0) -> [PixelFrame] {
        (0..<count).map { index in
            let t = Double(index) * dt
            let targetX = 30 + Double(index) * 3
            let aimIndex = max(0, index - lagFrames)
            let aimX = 30 + Double(aimIndex) * 3
            return frame(
                timestamp: t,
                targetCenter: PixelPoint(x: targetX, y: 45),
                crosshair: PixelPoint(x: aimX, y: 45)
            )
        }
    }

    static func verticalTracking(count: Int = 20, dt: TimeInterval = 1.0 / 30.0) -> [PixelFrame] {
        (0..<count).map { index in
            let y = 20 + Double(index) * 2
            return frame(
                timestamp: Double(index) * dt,
                targetCenter: PixelPoint(x: 80, y: y),
                crosshair: PixelPoint(x: 80, y: y - 3)
            )
        }
    }

    static func directionChange(count: Int = 24, dt: TimeInterval = 1.0 / 30.0) -> [PixelFrame] {
        (0..<count).map { index in
            let goingRight = index < count / 2
            let x = goingRight ? 30 + Double(index) * 3 : 30 + Double(count / 2) * 3 - Double(index - count / 2) * 3
            return frame(
                timestamp: Double(index) * dt,
                targetCenter: PixelPoint(x: x, y: 45),
                crosshair: PixelPoint(x: x - 4, y: 45)
            )
        }
    }

    static func overshoot(count: Int = 20, dt: TimeInterval = 1.0 / 30.0) -> [PixelFrame] {
        (0..<count).map { index in
            let target = PixelPoint(x: 90, y: 45)
            let aimX = index < 8 ? 40 + Double(index) * 8 : 90 + (index.isMultiple(of: 2) ? 10 : -8)
            return frame(
                timestamp: Double(index) * dt,
                targetCenter: target,
                crosshair: PixelPoint(x: aimX, y: 45)
            )
        }
    }

    static func trackingLoss(count: Int = 16, dt: TimeInterval = 1.0 / 30.0) -> [PixelFrame] {
        (0..<count).map { index in
            if index >= 8 && index <= 11 {
                let buffer = PixelBufferFactory.solid(width: 160, height: 90, color: .darkGray)!
                PixelBufferFactory.drawCrosshair(buffer, center: PixelPoint(x: 80, y: 45))
                return PixelFrame(buffer: buffer, timestamp: Double(index) * dt, source: .synthetic)!
            }
            return frame(
                timestamp: Double(index) * dt,
                targetCenter: PixelPoint(x: 50 + Double(index), y: 45),
                crosshair: PixelPoint(x: 48 + Double(index), y: 45)
            )
        }
    }

    static func irregularIntervals() -> [PixelFrame] {
        let stamps: [TimeInterval] = [0, 0.03, 0.04, 0.11, 0.12, 0.20, 0.21, 0.35]
        return stamps.enumerated().map { index, stamp in
            frame(
                timestamp: stamp,
                targetCenter: PixelPoint(x: 40 + Double(index) * 4, y: 45),
                crosshair: PixelPoint(x: 38 + Double(index) * 4, y: 45)
            )
        }
    }
}
