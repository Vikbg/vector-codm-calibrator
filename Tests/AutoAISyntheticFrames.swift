import CoreVideo
import Foundation
@testable import VECTOR

enum AutoAISyntheticFrames {
    static let bullseyeRed = PixelBufferFactory.BGRA(b: 28, g: 32, r: 220, a: 255)
    static let bullseyeWhite = PixelBufferFactory.BGRA(b: 245, g: 245, r: 245, a: 255)
    static let ledRed = PixelBufferFactory.BGRA(b: 20, g: 24, r: 255, a: 255)
    static let soldier = PixelBufferFactory.BGRA(b: 36, g: 38, r: 34, a: 255)
    static let rangeGray = PixelBufferFactory.BGRA(b: 78, g: 82, r: 80, a: 255)

    static func bullseyeFrame(
        width: Int = 240,
        height: Int = 136,
        timestamp: TimeInterval = 0,
        centers: [PixelPoint],
        radius: Double = 16,
        crosshair: PixelPoint? = nil
    ) -> PixelFrame {
        let buffer = PixelBufferFactory.solid(width: width, height: height, color: rangeGray)!
        for center in centers {
            drawBullseye(buffer, center: center, radius: radius)
        }
        if let crosshair {
            PixelBufferFactory.drawCrosshair(buffer, center: crosshair, arm: 4, color: .white)
        }
        return PixelFrame(buffer: buffer, timestamp: timestamp, source: .synthetic)!
    }

    static func drawBullseye(_ buffer: CVPixelBuffer, center: PixelPoint, radius: Double) {
        PixelBufferFactory.fillCircle(buffer, center: center, radius: radius, color: bullseyeRed)
        PixelBufferFactory.fillCircle(buffer, center: center, radius: radius * 0.78, color: bullseyeWhite)
        PixelBufferFactory.fillCircle(buffer, center: center, radius: radius * 0.58, color: bullseyeRed)
        PixelBufferFactory.fillCircle(buffer, center: center, radius: radius * 0.38, color: bullseyeWhite)
        PixelBufferFactory.fillCircle(buffer, center: center, radius: radius * 0.18, color: bullseyeRed)
    }

    static func noiseAndHUDFrame(width: Int = 240, height: Int = 136) -> PixelFrame {
        let buffer = PixelBufferFactory.solid(width: width, height: height, color: rangeGray)!
        PixelBufferFactory.fillCircle(buffer, center: PixelPoint(x: 22, y: 22), radius: 12, color: .white)
        PixelBufferFactory.fillCircle(buffer, center: PixelPoint(x: 214, y: 24), radius: 14, color: PixelBufferFactory.BGRA(b: 40, g: 40, r: 40, a: 255))
        PixelBufferFactory.fillRect(buffer, rect: PixelRect(x: 8, y: 120, width: 70, height: 10), color: PixelBufferFactory.BGRA(b: 20, g: 220, r: 220, a: 255))
        for index in 0..<40 {
            let x = 40 + (index * 17) % 160
            let y = 30 + (index * 11) % 80
            PixelBufferFactory.fillRect(
                buffer,
                rect: PixelRect(x: Double(x), y: Double(y), width: 2, height: 2),
                color: PixelBufferFactory.BGRA(b: UInt8(20 + index), g: UInt8(30 + index), r: UInt8(40 + index * 2), a: 255)
            )
        }
        return PixelFrame(buffer: buffer, timestamp: 0, source: .synthetic)!
    }

    static func ledBotFrame(
        width: Int = 240,
        height: Int = 136,
        timestamp: TimeInterval = 0,
        botCenter: PixelPoint,
        crosshair: PixelPoint? = nil
    ) -> PixelFrame {
        let buffer = PixelBufferFactory.solid(width: width, height: height, color: rangeGray)!
        PixelBufferFactory.fillRect(
            buffer,
            rect: PixelRect(x: botCenter.x - 10, y: botCenter.y - 8, width: 20, height: 42),
            color: soldier
        )
        PixelBufferFactory.fillCircle(buffer, center: PixelPoint(x: botCenter.x - 8, y: botCenter.y), radius: 3.2, color: ledRed)
        PixelBufferFactory.fillCircle(buffer, center: PixelPoint(x: botCenter.x + 8, y: botCenter.y), radius: 3.2, color: ledRed)
        if let crosshair {
            PixelBufferFactory.drawCrosshair(buffer, center: crosshair, arm: 4, color: .white)
        }
        return PixelFrame(buffer: buffer, timestamp: timestamp, source: .synthetic)!
    }

    static func sniperScopeFrame(width: Int = 240, height: Int = 136, timestamp: TimeInterval = 0) -> PixelFrame {
        let buffer = PixelBufferFactory.solid(width: width, height: height, color: .black)!
        let center = PixelPoint(x: Double(width) / 2, y: Double(height) / 2)
        let scopeRadius = Double(min(width, height)) * 0.40
        PixelBufferFactory.fillCircle(buffer, center: center, radius: scopeRadius + 4, color: PixelBufferFactory.BGRA(b: 40, g: 150, r: 190, a: 255))
        PixelBufferFactory.fillCircle(buffer, center: center, radius: scopeRadius, color: rangeGray)
        drawBullseye(buffer, center: PixelPoint(x: center.x + 18, y: center.y - 6), radius: 14)
        PixelBufferFactory.drawCrosshair(buffer, center: center, arm: 8, color: .white)
        return PixelFrame(buffer: buffer, timestamp: timestamp, source: .synthetic)!
    }

    /// Gold circular housing with visible HUD corners, closer to real CODM sniper ADS.
    static func goldSniperScopeFrame(width: Int = 240, height: Int = 136, timestamp: TimeInterval = 0) -> PixelFrame {
        let buffer = PixelBufferFactory.solid(width: width, height: height, color: rangeGray)!
        PixelBufferFactory.fillRect(buffer, rect: PixelRect(x: 8, y: 8, width: 28, height: 22), color: .white)
        PixelBufferFactory.fillRect(buffer, rect: PixelRect(x: 204, y: 10, width: 26, height: 20), color: PixelBufferFactory.BGRA(b: 40, g: 40, r: 40, a: 255))
        let center = PixelPoint(x: Double(width) / 2, y: Double(height) / 2)
        let scopeRadius = Double(min(width, height)) * 0.40
        PixelBufferFactory.fillCircle(buffer, center: center, radius: scopeRadius + 7, color: PixelBufferFactory.BGRA(b: 36, g: 142, r: 196, a: 255))
        PixelBufferFactory.fillCircle(buffer, center: center, radius: scopeRadius, color: PixelBufferFactory.BGRA(b: 70, g: 74, r: 72, a: 255))
        drawBullseye(buffer, center: PixelPoint(x: center.x + 16, y: center.y - 4), radius: 13)
        PixelBufferFactory.drawCrosshair(buffer, center: center, arm: 8, color: .white)
        return PixelFrame(buffer: buffer, timestamp: timestamp, source: .synthetic)!
    }

    static func hipfireFrame(width: Int = 240, height: Int = 136, timestamp: TimeInterval = 0) -> PixelFrame {
        let buffer = PixelBufferFactory.solid(width: width, height: height, color: rangeGray)!
        PixelBufferFactory.fillRect(
            buffer,
            rect: PixelRect(x: Double(width) * 0.62, y: Double(height) * 0.58, width: 70, height: 48),
            color: PixelBufferFactory.BGRA(b: 50, g: 70, r: 90, a: 255)
        )
        drawBullseye(buffer, center: PixelPoint(x: 150, y: 48), radius: 14)
        PixelBufferFactory.drawCrosshair(buffer, center: PixelPoint(x: Double(width) / 2, y: Double(height) / 2), arm: 4, color: .white)
        return PixelFrame(buffer: buffer, timestamp: timestamp, source: .synthetic)!
    }

    static func adsFrame(width: Int = 240, height: Int = 136, timestamp: TimeInterval = 0) -> PixelFrame {
        let buffer = PixelBufferFactory.solid(width: width, height: height, color: rangeGray)!
        PixelBufferFactory.fillRect(
            buffer,
            rect: PixelRect(x: Double(width) * 0.34, y: Double(height) * 0.46, width: 78, height: 62),
            color: PixelBufferFactory.BGRA(b: 28, g: 46, r: 72, a: 255)
        )
        PixelBufferFactory.fillRect(
            buffer,
            rect: PixelRect(x: Double(width) * 0.47, y: Double(height) * 0.40, width: 14, height: 28),
            color: PixelBufferFactory.BGRA(b: 18, g: 18, r: 18, a: 255)
        )
        drawBullseye(buffer, center: PixelPoint(x: 150, y: 42), radius: 13)
        PixelBufferFactory.drawCrosshair(buffer, center: PixelPoint(x: Double(width) / 2, y: Double(height) / 2), arm: 4, color: .white)
        return PixelFrame(buffer: buffer, timestamp: timestamp, source: .synthetic)!
    }

    static func trackingSequence(count: Int = 10, dt: TimeInterval = 1.0 / 30.0) -> [PixelFrame] {
        (0..<count).map { index in
            let target = PixelPoint(x: 70 + Double(index) * 6, y: 52)
            let aim = PixelPoint(x: 120, y: 68)
            return bullseyeFrame(
                timestamp: Double(index) * dt,
                centers: [target],
                radius: 15,
                crosshair: aim
            )
        }
    }
}
