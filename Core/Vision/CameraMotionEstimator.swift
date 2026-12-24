import Foundation

struct CameraMotionEstimate: Equatable, Sendable {
    /// Apparent camera rotation. Positive yaw looks right; positive pitch looks down in image space.
    var yawPixels: Double
    var pitchPixels: Double
    var yawDegrees: Double?
    var pitchDegrees: Double?
    var confidence: Double
    var method: String
}

/// Separates camera rotation from enemy motion using background optical flow.
struct CameraMotionEstimator: Sendable {
    var calibration: AngularCalibration?

    func estimate(flow: OpticalFlowEstimate) -> CameraMotionEstimate {
        // Background content moves opposite to camera rotation.
        let yawPixels = -flow.medianDisplacement.dx
        let pitchPixels = -flow.medianDisplacement.dy

        let yawDegrees: Double?
        let pitchDegrees: Double?
        if let calibration, calibration.isValid {
            yawDegrees = yawPixels * calibration.degreesPerPixelX
            pitchDegrees = pitchPixels * calibration.degreesPerPixelY
        } else {
            yawDegrees = nil
            pitchDegrees = nil
        }

        return CameraMotionEstimate(
            yawPixels: yawPixels,
            pitchPixels: pitchPixels,
            yawDegrees: yawDegrees,
            pitchDegrees: pitchDegrees,
            confidence: flow.confidence,
            method: flow.method
        )
    }

    /// Target motion independent of camera: observed target delta minus background flow.
    func targetMotionIndependentOfCamera(
        targetDelta: PixelVector,
        flow: OpticalFlowEstimate
    ) -> PixelVector {
        PixelVector(
            dx: targetDelta.dx - flow.medianDisplacement.dx,
            dy: targetDelta.dy - flow.medianDisplacement.dy
        )
    }
}
