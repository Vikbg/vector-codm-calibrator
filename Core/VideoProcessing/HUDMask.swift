import Foundation

/// Masks typical HUD regions so optical flow prefers static world content.
struct HUDMask: Equatable, Sendable {
    var imageWidth: Double
    var imageHeight: Double
    var reticleExclusionRadius: Double
    var edgeBandFraction: Double

    init(
        imageWidth: Double,
        imageHeight: Double,
        reticleExclusionRadius: Double = 36,
        edgeBandFraction: Double = 0.12
    ) {
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.reticleExclusionRadius = reticleExclusionRadius
        self.edgeBandFraction = edgeBandFraction
    }

    func isBackgroundCandidate(_ point: PixelPoint, reticle: PixelPoint?) -> Bool {
        guard imageWidth > 0, imageHeight > 0 else { return false }
        let bandX = imageWidth * edgeBandFraction
        let bandY = imageHeight * edgeBandFraction
        if point.x < bandX || point.y < bandY || point.x > imageWidth - bandX || point.y > imageHeight - bandY {
            return false
        }
        if let reticle, point.distance(to: reticle) <= reticleExclusionRadius {
            return false
        }
        return true
    }
}
