import CoreGraphics
import Foundation

/// Pixel-space point with origin at the top-left of the image.
struct PixelPoint: Equatable, Hashable, Sendable, Codable {
    var x: Double
    var y: Double

    static let zero = PixelPoint(x: 0, y: 0)

    func distance(to other: PixelPoint) -> Double {
        hypot(other.x - x, other.y - y)
    }

    static func + (lhs: PixelPoint, rhs: PixelVector) -> PixelPoint {
        PixelPoint(x: lhs.x + rhs.dx, y: lhs.y + rhs.dy)
    }

    static func - (lhs: PixelPoint, rhs: PixelPoint) -> PixelVector {
        PixelVector(dx: lhs.x - rhs.x, dy: lhs.y - rhs.y)
    }
}

struct PixelVector: Equatable, Hashable, Sendable, Codable {
    var dx: Double
    var dy: Double

    static let zero = PixelVector(dx: 0, dy: 0)

    var magnitude: Double { hypot(dx, dy) }

    var directionRadians: Double { atan2(dy, dx) }

    static func - (lhs: PixelVector, rhs: PixelVector) -> PixelVector {
        PixelVector(dx: lhs.dx - rhs.dx, dy: lhs.dy - rhs.dy)
    }

    static func * (lhs: PixelVector, rhs: Double) -> PixelVector {
        PixelVector(dx: lhs.dx * rhs, dy: lhs.dy * rhs)
    }
}

/// Axis-aligned box in pixel coordinates, origin top-left.
struct PixelRect: Equatable, Hashable, Sendable, Codable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    var center: PixelPoint {
        PixelPoint(x: x + width / 2, y: y + height / 2)
    }

    var area: Double { max(0, width) * max(0, height) }

    func contains(_ point: PixelPoint) -> Bool {
        point.x >= x && point.y >= y && point.x <= x + width && point.y <= y + height
    }

    func clamped(toWidth width: Double, height: Double) -> PixelRect {
        let clampedX = min(max(0, x), max(0, width - 1))
        let clampedY = min(max(0, y), max(0, height - 1))
        let maxWidth = max(1, width - clampedX)
        let maxHeight = max(1, height - clampedY)
        return PixelRect(
            x: clampedX,
            y: clampedY,
            width: min(max(1, self.width), maxWidth),
            height: min(max(1, self.height), maxHeight)
        )
    }

    /// Vision uses a normalized rectangle with origin at the bottom-left.
    func visionNormalized(imageWidth: Double, imageHeight: Double) -> CGRect {
        guard imageWidth > 0, imageHeight > 0 else { return .zero }
        let nx = x / imageWidth
        let nyTop = y / imageHeight
        let nw = width / imageWidth
        let nh = height / imageHeight
        return CGRect(x: nx, y: 1 - nyTop - nh, width: nw, height: nh)
    }

    static func fromVisionNormalized(_ rect: CGRect, imageWidth: Double, imageHeight: Double) -> PixelRect {
        let x = rect.origin.x * imageWidth
        let width = rect.size.width * imageWidth
        let height = rect.size.height * imageHeight
        let y = (1 - rect.origin.y - rect.size.height) * imageHeight
        return PixelRect(x: x, y: y, width: width, height: height)
    }
}

enum MeasurementUnit: String, Equatable, Sendable, Codable {
    case pixels
    case degrees
    case seconds
    case ratio

    var symbol: String {
        switch self {
        case .pixels: "px"
        case .degrees: "°"
        case .seconds: "s"
        case .ratio: ""
        }
    }

    var displayName: String {
        switch self {
        case .pixels: "pixels"
        case .degrees: "degrés"
        case .seconds: "secondes"
        case .ratio: "taux"
        }
    }
}

struct AngularCalibration: Equatable, Sendable, Codable {
    var horizontalFOVDegrees: Double
    var verticalFOVDegrees: Double
    var imageWidth: Double
    var imageHeight: Double

    var isValid: Bool {
        horizontalFOVDegrees > 1 && horizontalFOVDegrees < 179
            && verticalFOVDegrees > 1 && verticalFOVDegrees < 179
            && imageWidth > 1 && imageHeight > 1
    }

    var degreesPerPixelX: Double {
        guard isValid else { return 0 }
        return horizontalFOVDegrees / imageWidth
    }

    var degreesPerPixelY: Double {
        guard isValid else { return 0 }
        return verticalFOVDegrees / imageHeight
    }

    func degrees(fromPixelDelta delta: PixelVector) -> PixelVector {
        PixelVector(dx: delta.dx * degreesPerPixelX, dy: delta.dy * degreesPerPixelY)
    }

    func degrees(fromPixelDistance distance: Double, axis: Axis) -> Double {
        switch axis {
        case .horizontal: distance * degreesPerPixelX
        case .vertical: distance * degreesPerPixelY
        case .radial:
            hypot(distance * degreesPerPixelX, distance * degreesPerPixelY)
        }
    }

    enum Axis: String, Sendable, Codable {
        case horizontal
        case vertical
        case radial
    }
}
