import XCTest
@testable import VECTOR

final class ChartSeriesBuilderTests: XCTestCase {
    func testUncalibratedSeriesNeverDisplaysDegrees() {
        let series = AimErrorSeries(
            timestamps: [0, 0.1],
            errorX: [6, 4],
            errorY: [8, 3],
            errorMagnitude: [10, 5],
            velocityErrorMagnitude: [0, 4],
            unit: .pixels
        )
        let points = ChartSeriesBuilder.aimPoints(series: series, calibration: nil)
        XCTAssertEqual(ChartSeriesBuilder.gatedUnit(series: series, calibration: nil), .pixels)
        XCTAssertTrue(points.allSatisfy { $0.unit == .pixels })
        XCTAssertEqual(points[0].error, 10, accuracy: 0.0001)
        XCTAssertEqual(points[1].velocity, 4, accuracy: 0.0001)
    }

    func testDegreeSeriesIsGatedWithoutValidFOVCalibration() {
        let series = AimErrorSeries(
            timestamps: [0],
            errorX: [9],
            errorY: [0],
            errorMagnitude: [9],
            velocityErrorMagnitude: [0],
            unit: .degrees
        )
        XCTAssertEqual(ChartSeriesBuilder.gatedUnit(series: series, calibration: nil), .pixels)
        let invalid = AngularCalibration(
            horizontalFOVDegrees: 0,
            verticalFOVDegrees: 0,
            imageWidth: 180,
            imageHeight: 100
        )
        XCTAssertEqual(ChartSeriesBuilder.gatedUnit(series: series, calibration: invalid), .pixels)
    }

    func testValidCalibrationKeepsDegreeUnits() {
        let calibration = AngularCalibration(
            horizontalFOVDegrees: 90,
            verticalFOVDegrees: 50,
            imageWidth: 180,
            imageHeight: 100
        )
        let series = AimErrorSeries(
            timestamps: [0],
            errorX: [9],
            errorY: [0],
            errorMagnitude: [9],
            velocityErrorMagnitude: [1],
            unit: .degrees
        )
        let points = ChartSeriesBuilder.aimPoints(series: series, calibration: calibration)
        XCTAssertEqual(points.first?.unit, .degrees)
        XCTAssertEqual(points.first?.error ?? 0, 9, accuracy: 0.0001)
    }

    func testGaussianProcessCurveIncludesUncertaintyBandAndObservedTrials() {
        var process = GaussianProcess(lengthScale: 12, signalVariance: 1, defaultNoise: 0.02)
        process.add(GaussianProcessObservation(x: 100, y: 0.8, noise: 0.02))
        process.add(GaussianProcessObservation(x: 140, y: 0.4, noise: 0.02))
        let curve = ChartSeriesBuilder.gaussianProcessCurve(
            process: process,
            bounds: 80...180,
            sampleCount: 11
        )
        XCTAssertEqual(curve.count, 11)
        XCTAssertEqual(curve.first?.sensitivity ?? 0, 80, accuracy: 0.0001)
        XCTAssertEqual(curve.last?.sensitivity ?? 0, 180, accuracy: 0.0001)
        for point in curve {
            XCTAssertLessThanOrEqual(point.lower, point.mean)
            XCTAssertGreaterThanOrEqual(point.upper, point.mean)
            XCTAssertGreaterThan(point.upper - point.lower, 0)
        }

        let trial = OptimizationTrial(
            id: UUID(),
            date: Date(),
            parameterKey: "camera",
            sensitivity: 140,
            cost: 0.4,
            noise: 0.02,
            phase: .candidateB,
            exercise: .horizontalTracking
        )
        let observed = ChartSeriesBuilder.observedTrials([trial])
        XCTAssertEqual(observed.count, 1)
        XCTAssertEqual(observed[0].sensitivity, 140)
    }

    func testABAComparisonAveragesEachPhase() {
        let trials = [
            trial(cost: 0.8, phase: .baselineA),
            trial(cost: 0.7, phase: .baselineA),
            trial(cost: 0.4, phase: .candidateB),
            trial(cost: 0.75, phase: .confirmA)
        ]
        let bars = ChartSeriesBuilder.abaComparison(trials)
        XCTAssertEqual(bars.first(where: { $0.phase == .baselineA })?.meanCost ?? 0, 0.75, accuracy: 0.0001)
        XCTAssertEqual(bars.first(where: { $0.phase == .candidateB })?.sampleCount, 1)
        XCTAssertEqual(bars.first(where: { $0.phase == .confirmA })?.meanCost ?? 0, 0.75, accuracy: 0.0001)
    }

    private func trial(cost: Double, phase: TrialPhase) -> OptimizationTrial {
        OptimizationTrial(
            id: UUID(),
            date: Date(),
            parameterKey: "camera",
            sensitivity: 100,
            cost: cost,
            noise: 0.03,
            phase: phase,
            exercise: .horizontalTracking
        )
    }
}
