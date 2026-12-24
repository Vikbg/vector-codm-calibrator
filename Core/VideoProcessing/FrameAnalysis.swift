import Foundation

struct FrameAnalysis: Equatable, Sendable {
    var timestamp: TimeInterval
    var crosshair: CrosshairObservation
    var target: TargetTrackSample
    var flow: OpticalFlowEstimate
    var camera: CameraMotionEstimate
    var pixelError: PixelVector
    var angularError: PixelVector?
}

struct FrameProcessingPipeline: Sendable {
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

    mutating func reset() {
        enemyEngine.reset()
        opticalFlowEngine.reset()
    }

    mutating func process(_ frame: PixelFrame) async -> FrameAnalysis {
        let crosshair = crosshairEngine.detect(in: frame)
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
        return FrameAnalysis(
            timestamp: frame.timestamp,
            crosshair: crosshair,
            target: target,
            flow: flow,
            camera: camera,
            pixelError: pixelError,
            angularError: angularError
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
