import XCTest
@testable import VECTOR

final class VisionPipelineTests: XCTestCase {
    func testCrosshairDetectionDoesNotBlindlyUseImageCenter() {
        let engine = CrosshairDetectionEngine()
        engine.calibration.offsetX = 12
        engine.calibration.offsetY = -6
        let expected = PixelPoint(x: 80 + 12, y: 45 - 6)
        let frame = SyntheticSequenceFactory.frame(
            timestamp: 0,
            targetCenter: PixelPoint(x: 40, y: 40),
            crosshair: expected
        )
        let observation = engine.detect(in: frame)
        XCTAssertEqual(observation.position.x, expected.x, accuracy: 2)
        XCTAssertEqual(observation.position.y, expected.y, accuracy: 2)
        XCTAssertFalse(observation.usedManualFallback)
    }

    func testManualCrosshairFallbackUsesCalibrationOffset() {
        let engine = CrosshairDetectionEngine()
        engine.calibration.preferAutomaticDetection = false
        engine.calibration.offsetX = 10
        engine.calibration.offsetY = 4
        let frame = SyntheticSequenceFactory.frame(
            timestamp: 0,
            targetCenter: PixelPoint(x: 40, y: 40),
            crosshair: PixelPoint(x: 80, y: 45)
        )
        let observation = engine.detect(in: frame)
        XCTAssertTrue(observation.usedManualFallback)
        XCTAssertEqual(observation.position.x, 90, accuracy: 0.001)
        XCTAssertEqual(observation.position.y, 49, accuracy: 0.001)
    }

    func testColorBlobTracksHorizontalMotion() async {
        let detector = ColorBlobDetector()
        let frames = SyntheticSequenceFactory.horizontalTracking(count: 8, lagFrames: 0)
        var centers: [Double] = []
        for frame in frames {
            let detections = await detector.detect(in: frame)
            XCTAssertEqual(detections.count, 1)
            centers.append(detections[0].center.x)
        }
        XCTAssertGreaterThan(centers.last ?? 0, centers.first ?? 0)
    }

    func testTrackingLossIsExplicitWhenTargetDisappears() async {
        let engine = EnemyDetectionEngine(lossThreshold: 2)
        engine.detector = ColorBlobDetector()
        let frames = SyntheticSequenceFactory.trackingLoss()
        var lostCount = 0
        for frame in frames {
            let sample = await engine.process(frame)
            if sample.lost { lostCount += 1 }
        }
        XCTAssertGreaterThan(lostCount, 0)
    }

    func testDirectionChangeIsDetected() async {
        let engine = EnemyDetectionEngine()
        engine.detector = ColorBlobDetector()
        let frames = SyntheticSequenceFactory.directionChange()
        var sawChange = false
        for frame in frames {
            let sample = await engine.process(frame)
            if sample.directionChanged { sawChange = true }
        }
        XCTAssertTrue(sawChange)
    }

    func testOpticalFlowPrefersBackgroundShift() {
        let first = SyntheticSequenceFactory.frame(
            timestamp: 0,
            targetCenter: PixelPoint(x: 40, y: 40),
            crosshair: PixelPoint(x: 80, y: 45),
            backgroundShift: 0
        )
        guard let shifted = PixelBufferFactory.shiftedCopy(of: first.buffer, dx: 4, dy: 0) else {
            return XCTFail("Unable to shift synthetic buffer")
        }
        let second = PixelFrame(buffer: shifted, timestamp: 0.03, source: .synthetic)!
        let engine = OpticalFlowEngine()
        engine.stride = 4
        engine.mask = HUDMask(imageWidth: 160, imageHeight: 90, reticleExclusionRadius: 12, edgeBandFraction: 0)
        _ = engine.estimate(current: first, reticle: PixelPoint(x: 80, y: 45))
        let flow = engine.blockMatch(from: first.buffer, to: second.buffer, reticle: PixelPoint(x: 84, y: 45))
        XCTAssertGreaterThan(flow.sampleCount, 0)
        XCTAssertEqual(flow.medianDisplacement.dx, 4, accuracy: 2.5)
    }

    func testCameraMotionIsOppositeOfBackgroundFlow() {
        let estimator = CameraMotionEstimator()
        let flow = OpticalFlowEstimate(
            medianDisplacement: PixelVector(dx: 5, dy: -2),
            confidence: 0.8,
            sampleCount: 20,
            method: "test"
        )
        let camera = estimator.estimate(flow: flow)
        XCTAssertEqual(camera.yawPixels, -5, accuracy: 0.0001)
        XCTAssertEqual(camera.pitchPixels, 2, accuracy: 0.0001)
        XCTAssertNil(camera.yawDegrees)
    }

    func testPipelineProducesPixelErrorsForSyntheticTracking() async {
        let pipeline = FrameProcessingPipeline()
        pipeline.enemyEngine.detector = ColorBlobDetector()
        let frames = SyntheticSequenceFactory.horizontalTracking(count: 10, lagFrames: 2)
        var samples: [AimSample] = []
        for frame in frames {
            let analysis = await pipeline.process(frame)
            samples.append(pipeline.aimSample(from: analysis))
        }
        let report = AimMetricsEngine().report(from: samples)
        XCTAssertEqual(report.unit, .pixels)
        XCTAssertGreaterThan(report.rmse.value, 0)
        XCTAssertGreaterThanOrEqual(report.trackingLag.value, 0)
    }
}
