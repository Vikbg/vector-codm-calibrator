import XCTest
@testable import VECTOR

final class GaussianProcessOptimizerTests: XCTestCase {
    func testGaussianProcessInterpolatesNoisySamples() {
        var process = GaussianProcess(lengthScale: 10, signalVariance: 1, defaultNoise: 0.01)
        process.add(GaussianProcessObservation(x: 100, y: 1.0, noise: 0.01))
        process.add(GaussianProcessObservation(x: 140, y: 0.4, noise: 0.01))
        process.add(GaussianProcessObservation(x: 180, y: 0.9, noise: 0.01))

        let nearBest = process.predict(at: 140)
        XCTAssertEqual(nearBest.mean, 0.4, accuracy: 0.15)
        XCTAssertGreaterThan(nearBest.variance, 0)
    }

    func testExpectedImprovementPrefersUnexploredBetterRegion() {
        var process = GaussianProcess(lengthScale: 12, signalVariance: 1, defaultNoise: 0.02)
        process.add(GaussianProcessObservation(x: 80, y: 1.2, noise: 0.02))
        process.add(GaussianProcessObservation(x: 120, y: 0.5, noise: 0.02))
        let eiNearBest = process.expectedImprovement(at: 120, bestObserved: 0.5)
        let eiFar = process.expectedImprovement(at: 200, bestObserved: 0.5)
        XCTAssertGreaterThan(eiFar, eiNearBest)
    }

    func testCostFunctionUsesConfigurableWeights() {
        var weights = ExerciseWeights()
        weights.horizontalTracking = 1
        weights.flick = 0
        let cost = CostFunction(weights: weights)
        let tracking = dummyResult(.horizontalTracking, cost: 0.8)
        let flick = dummyResult(.flick, cost: 0.1)
        XCTAssertEqual(cost.evaluate([tracking, flick]), 0.8, accuracy: 0.0001)
    }

    func testOptimizerDoesNotRecommendAfterSingleTrial() {
        var optimizer = SensitivityOptimizer()
        let trial = OptimizationTrial(
            id: UUID(),
            date: Date(),
            parameterKey: "camera",
            sensitivity: 100,
            cost: 0.8,
            noise: 0.05,
            phase: .baselineA,
            exercise: .horizontalTracking
        )
        optimizer.record(trial: trial)
        let recommendation = optimizer.recommend(
            parameterKey: "camera",
            parameterLabel: "Caméra",
            currentValue: 100,
            latestResults: [dummyResult(.horizontalTracking, cost: 0.8)],
            trials: [trial]
        )
        XCTAssertNil(recommendation)
    }

    func testABARequiresReliableImprovement() {
        var optimizer = SensitivityOptimizer()
        let trials = [
            trial(sensitivity: 100, cost: 0.80, phase: .baselineA),
            trial(sensitivity: 120, cost: 0.40, phase: .candidateB),
            trial(sensitivity: 100, cost: 0.78, phase: .confirmA)
        ]
        for item in trials {
            optimizer.record(trial: item)
        }
        let assessment = optimizer.abaAssessment(trials: trials)
        XCTAssertTrue(assessment.ready)

        let recommendation = optimizer.recommend(
            parameterKey: "camera",
            parameterLabel: "Caméra",
            currentValue: 100,
            latestResults: [dummyResult(.horizontalTracking, cost: 0.4)],
            trials: trials
        )
        XCTAssertNotNil(recommendation)
        XCTAssertEqual(recommendation?.oldValue, 100)
        XCTAssertNotEqual(recommendation?.proposedValue, 100)
    }

    private func dummyResult(_ exercise: ExerciseKind, cost: Double) -> ExerciseResult {
        let reliability = ReliabilityIndicator(level: .moderate, score: 0.6, sampleCount: 20, notes: [])
        let measured = MeasuredValue(value: 1, unit: .pixels, reliability: reliability)
        let metrics = AimMetricsReport(
            unit: .pixels,
            rmse: measured,
            mae: measured,
            maxError: measured,
            variance: measured,
            standardDeviation: measured,
            settlingTime: MeasuredValue(value: 0.2, unit: .seconds, reliability: reliability),
            meanOvershoot: measured,
            trackingLag: MeasuredValue(value: 0.05, unit: .seconds, reliability: reliability),
            timeOnTargetRate: MeasuredValue(value: 0.5, unit: .ratio, reliability: reliability),
            acquisitionTime: MeasuredValue(value: 0.3, unit: .seconds, reliability: reliability),
            rotationRegularity: MeasuredValue(value: 0.7, unit: .ratio, reliability: reliability),
            sampleCount: 20,
            trackingCoverage: 1,
            reliability: reliability
        )
        return ExerciseResult(
            exercise: exercise,
            metrics: metrics,
            axisBias: 0,
            directionChangeRecovery: 0,
            correctionCount: 0,
            estimatedRotationDegrees: nil,
            rotationErrorDegrees: nil,
            notes: [],
            normalizedCost: cost
        )
    }

    private func trial(sensitivity: Double, cost: Double, phase: TrialPhase) -> OptimizationTrial {
        OptimizationTrial(
            id: UUID(),
            date: Date(),
            parameterKey: "camera",
            sensitivity: sensitivity,
            cost: cost,
            noise: 0.03,
            phase: phase,
            exercise: .horizontalTracking
        )
    }
}
