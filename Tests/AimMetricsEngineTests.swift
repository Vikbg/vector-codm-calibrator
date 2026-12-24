import XCTest
@testable import VECTOR

final class AimMetricsEngineTests: XCTestCase {
    func testErrorDefinitionUsesTargetMinusCrosshair() {
        let engine = AimMetricsEngine()
        let samples = [
            AimSample(
                timestamp: 0,
                crosshair: PixelPoint(x: 10, y: 10),
                target: PixelPoint(x: 16, y: 18),
                trackingLost: false,
                onTarget: false
            )
        ]
        let series = engine.errorSeries(from: samples)
        XCTAssertEqual(series.unit, .pixels)
        XCTAssertEqual(series.errorX[0], 6, accuracy: 0.0001)
        XCTAssertEqual(series.errorY[0], 8, accuracy: 0.0001)
        XCTAssertEqual(series.errorMagnitude[0], 10, accuracy: 0.0001)
    }

    func testRMSEAndMAEMatchKnownValues() {
        let engine = AimMetricsEngine()
        XCTAssertEqual(engine.rootMeanSquare([3, 4]), 3.5355339, accuracy: 0.0001)
        XCTAssertEqual(engine.meanAbsolute([-2, 4, -6]), 4, accuracy: 0.0001)
    }

    func testUncalibratedReportStaysInPixels() {
        let engine = AimMetricsEngine()
        let samples = SyntheticSequenceFactory.horizontalTracking().enumerated().map { index, _ in
            AimSample(
                timestamp: Double(index) / 30,
                crosshair: PixelPoint(x: 40, y: 40),
                target: PixelPoint(x: 50, y: 40),
                trackingLost: false,
                onTarget: false
            )
        }
        let report = engine.report(from: samples)
        XCTAssertEqual(report.unit, .pixels)
        XCTAssertEqual(report.rmse.unit, .pixels)
        XCTAssertNotEqual(report.rmse.unit, .degrees)
        XCTAssertEqual(report.rmse.value, 10, accuracy: 0.001)
    }

    func testCalibratedReportUsesDegrees() {
        var engine = AimMetricsEngine()
        engine.calibration = AngularCalibration(
            horizontalFOVDegrees: 90,
            verticalFOVDegrees: 50,
            imageWidth: 180,
            imageHeight: 100
        )
        let samples = [
            AimSample(
                timestamp: 0,
                crosshair: PixelPoint(x: 0, y: 0),
                target: PixelPoint(x: 18, y: 0),
                trackingLost: false,
                onTarget: false
            ),
            AimSample(
                timestamp: 0.1,
                crosshair: PixelPoint(x: 0, y: 0),
                target: PixelPoint(x: 18, y: 0),
                trackingLost: false,
                onTarget: false
            )
        ]
        let report = engine.report(from: samples)
        XCTAssertEqual(report.unit, .degrees)
        XCTAssertEqual(report.rmse.value, 9, accuracy: 0.001)
    }

    func testTrackingLossLowersCoverage() {
        let engine = AimMetricsEngine()
        let samples = [
            AimSample(timestamp: 0, crosshair: .zero, target: PixelPoint(x: 4, y: 0), trackingLost: false, onTarget: false),
            AimSample(timestamp: 0.1, crosshair: .zero, target: .zero, trackingLost: true, onTarget: false)
        ]
        let report = engine.report(from: samples)
        XCTAssertEqual(report.trackingCoverage, 0.5, accuracy: 0.0001)
        XCTAssertEqual(report.sampleCount, 1)
    }

    func testVelocityErrorUsesFiniteDifferences() {
        let engine = AimMetricsEngine()
        let samples = [
            AimSample(timestamp: 0, crosshair: PixelPoint(x: 0, y: 0), target: PixelPoint(x: 0, y: 0), trackingLost: false, onTarget: true),
            AimSample(timestamp: 1, crosshair: PixelPoint(x: 2, y: 0), target: PixelPoint(x: 6, y: 0), trackingLost: false, onTarget: false)
        ]
        let series = engine.errorSeries(from: samples)
        XCTAssertEqual(series.velocityErrorMagnitude[1], 4, accuracy: 0.0001)
    }
}
