import Foundation

actor SessionAnalyzer {
    private var pipeline: FrameProcessingPipeline
    private(set) var samples: [AimSample] = []
    private(set) var analyses: [FrameAnalysis] = []
    private(set) var cameraYawDegrees: [Double] = []
    private(set) var framesWithTarget = 0
    private(set) var lastProvenance: DetectorProvenance = .unavailable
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
        pipeline.reset()
        if let manualTarget {
            pipeline.enemyEngine.selectTarget(manualTarget)
        }
        samples.removeAll()
        analyses.removeAll()
        cameraYawDegrees.removeAll()
        framesWithTarget = 0
        lastProvenance = detector.identifier == "color-blob" ? .synthetic : (
            detector.identifier == "hybrid-coreml-cv" ? .hybrid :
            detector.identifier == "vision-cv-targets-leds" ? .visionCV :
            detector.identifier == "coreml-user-imported" ? .coreML :
            manualTarget == nil ? .unavailable : .manual
        )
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
        if !analysis.target.lost {
            framesWithTarget += 1
        }
        lastProvenance = analysis.detectorProvenance
        if let yaw = analysis.camera.yawDegrees {
            cameraYawDegrees.append(yaw)
        }
        return analysis
    }

    func snapshot() -> (samples: [AimSample], analyses: [FrameAnalysis], yaw: [Double]) {
        (samples, analyses, cameraYawDegrees)
    }

    func diagnostics(timestampRegularity: Double = 1) -> ClipAimDiagnostics {
        AimStateDiagnosticsBuilder.build(
            analyses: analyses,
            samples: samples,
            provenance: lastProvenance,
            timestampRegularity: timestampRegularity
        )
    }
}
