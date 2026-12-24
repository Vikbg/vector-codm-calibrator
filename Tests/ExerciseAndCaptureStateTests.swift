import XCTest
@testable import VECTOR

final class ExerciseAndCaptureStateTests: XCTestCase {
    func testEachExerciseProducesDedicatedNotes() {
        let samples = [
            AimSample(timestamp: 0, crosshair: .zero, target: PixelPoint(x: 3, y: 1), trackingLost: false, onTarget: false),
            AimSample(timestamp: 0.1, crosshair: PixelPoint(x: 1, y: 0), target: PixelPoint(x: 4, y: 1), trackingLost: false, onTarget: false),
            AimSample(timestamp: 0.2, crosshair: PixelPoint(x: 2, y: 0), target: PixelPoint(x: 5, y: 1), trackingLost: false, onTarget: false)
        ]
        let analyzer = ExerciseAnalyzer()
        for exercise in ExerciseKind.allCases {
            let result = analyzer.analyze(exercise: exercise, samples: samples)
            XCTAssertEqual(result.exercise, exercise)
            XCTAssertFalse(result.notes.isEmpty)
            XCTAssertEqual(result.metrics.unit, .pixels)
        }
    }

    func testCaptureStatePauseResumeAndInterruption() {
        XCTAssertTrue(CaptureSessionState.capturing.canPause)
        XCTAssertTrue(CaptureSessionState.paused.canResume)
        XCTAssertEqual(CaptureSessionState.interrupted("stop").statusMessage, "stop")
        XCTAssertFalse(CaptureSessionState.interrupted("stop").isBusy)
    }

    func testAdaptiveSamplerResetAfterInterruption() {
        var sampler = AdaptiveSampler(targetFramesPerSecond: 15)
        XCTAssertTrue(sampler.shouldAnalyze(timestamp: 1))
        sampler.reset()
        XCTAssertEqual(sampler.acceptedCount, 0)
        XCTAssertTrue(sampler.shouldAnalyze(timestamp: 1.01))
    }

    func testUnavailableCoreMLDetectorDoesNotInventTargets() async {
        let detector = UnavailableCoreMLDetector()
        let frame = SyntheticSequenceFactory.frame(
            timestamp: 0,
            targetCenter: PixelPoint(x: 40, y: 40),
            crosshair: PixelPoint(x: 80, y: 45)
        )
        let detections = await detector.detect(in: frame)
        XCTAssertTrue(detections.isEmpty)
        XCTAssertFalse(detector.isGameSpecificModel)
    }
}
