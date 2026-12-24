import Foundation

actor SessionAnalyzer {
    private var pipeline: FrameProcessingPipeline
    private(set) var samples: [AimSample] = []
    private(set) var analyses: [FrameAnalysis] = []
    private(set) var cameraYawDegrees: [Double] = []
    private var interrupted = false

    init(pipeline: FrameProcessingPipeline = FrameProcessingPipeline()) {
        self.pipeline = pipeline
    }

    func configure(
        crosshair: CrosshairCalibration,
        calibration: AngularCalibration?,
        manualTarget: PixelRect?,
        detector: any TargetDetector
    ) {
        pipeline.crosshairEngine.calibration = crosshair
        pipeline.cameraEstimator.calibration = calibration
        pipeline.enemyEngine.detector = detector
        if let manualTarget {
            pipeline.enemyEngine.selectTarget(manualTarget)
        }
        pipeline.reset()
        samples.removeAll()
        analyses.removeAll()
        cameraYawDegrees.removeAll()
        interrupted = false
    }

    func markInterrupted() {
        interrupted = true
    }

    func markResumed() {
        interrupted = false
    }

    func process(_ frame: PixelFrame) async -> FrameAnalysis? {
        guard !interrupted else { return nil }
        let analysis = await pipeline.process(frame)
        analyses.append(analysis)
        samples.append(pipeline.aimSample(from: analysis))
        if let yaw = analysis.camera.yawDegrees {
            cameraYawDegrees.append(yaw)
        }
        return analysis
    }

    func snapshot() -> (samples: [AimSample], analyses: [FrameAnalysis], yaw: [Double]) {
        (samples, analyses, cameraYawDegrees)
    }
}
