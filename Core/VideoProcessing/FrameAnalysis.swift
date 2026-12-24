import Foundation

struct FrameAnalysis: Equatable, Sendable {
    var timestamp: TimeInterval
    var crosshair: CrosshairObservation
    var target: TargetTrackSample
    var flow: OpticalFlowEstimate
    var camera: CameraMotionEstimate
    var pixelError: PixelVector
    var angularError: PixelVector?
    var aimState: AimStateObservation
    var detections: [TargetDetection]
    var detectorProvenance: DetectorProvenance
}

final class FrameProcessingPipeline: @unchecked Sendable {
    var crosshairEngine: CrosshairDetectionEngine
    var enemyEngine: EnemyDetectionEngine
    var opticalFlowEngine: OpticalFlowEngine
    var cameraEstimator: CameraMotionEstimator
    var onTargetRadiusPixels: Double

    init(
        crosshairEngine: CrosshairDetectionEngine = CrosshairDetectionEngine(),
        enemyEngine: EnemyDetectionEngine = EnemyDetectionEngine(),
        opticalFlowEngine: OpticalFlowEngine = OpticalFlowEngine(),
        cameraEstimator: CameraMotionEstimator = CameraMotionEstimator(),
        onTargetRadiusPixels: Double = 18
    ) {
        self.crosshairEngine = crosshairEngine
        self.enemyEngine = enemyEngine
        self.opticalFlowEngine = opticalFlowEngine
        self.cameraEstimator = cameraEstimator
        self.onTargetRadiusPixels = onTargetRadiusPixels
    }

    func reset() {
        enemyEngine.reset()
        opticalFlowEngine.reset()
    }

    func process(_ frame: PixelFrame) async -> FrameAnalysis {
        let crosshair = crosshairEngine.detect(in: frame)
        enemyEngine.preferredReticle = crosshair.position
        opticalFlowEngine.mask = HUDMask(
            imageWidth: Double(frame.width),
            imageHeight: Double(frame.height)
        )
        let flow = opticalFlowEngine.estimate(current: frame, reticle: crosshair.position)
        let camera = cameraEstimator.estimate(flow: flow)
        let target = await enemyEngine.process(frame)
        let pixelError = target.detection.center - crosshair.position
        let angularError: PixelVector?
        if let calibration = cameraEstimator.calibration, calibration.isValid {
            angularError = calibration.degrees(fromPixelDelta: pixelError)
        } else {
            angularError = nil
        }

        let hybrid = enemyEngine.detector as? HybridCODMDetector
        let aimState = hybrid?.lastAimState ?? AimStateClassifier().classify(in: frame)
        let detections = hybrid?.lastDetections ?? (target.lost ? [] : [target.detection])
        let provenance: DetectorProvenance
        if enemyEngine.manualSelection != nil, !enemyEngine.detector.usesAutomaticDetection {
            provenance = .manual
        } else if let hybrid {
            provenance = hybrid.provenance
        } else if enemyEngine.detector.identifier == "color-blob" {
            provenance = .synthetic
        } else if enemyEngine.detector.identifier == "coreml-user-imported" {
            provenance = .coreML
        } else {
            provenance = target.detection.provenance
        }

        return FrameAnalysis(
            timestamp: frame.timestamp,
            crosshair: crosshair,
            target: target,
            flow: flow,
            camera: camera,
            pixelError: pixelError,
            angularError: angularError,
            aimState: aimState,
            detections: detections,
            detectorProvenance: provenance
        )
    }

    func aimSample(from analysis: FrameAnalysis) -> AimSample {
        AimSample(
            timestamp: analysis.timestamp,
            crosshair: analysis.crosshair.position,
            target: analysis.target.detection.center,
            trackingLost: analysis.target.lost,
            onTarget: !analysis.target.lost && analysis.crosshair.position.distance(to: analysis.target.detection.center) <= onTargetRadiusPixels
        )
    }
}
