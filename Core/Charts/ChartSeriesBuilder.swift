import Foundation

struct AimChartPoint: Equatable, Identifiable, Sendable {
    var id: Int
    var time: Double
    var error: Double
    var velocity: Double
    var unit: MeasurementUnit
}

struct GaussianProcessCurvePoint: Equatable, Identifiable, Sendable {
    var id: Int
    var sensitivity: Double
    var mean: Double
    var lower: Double
    var upper: Double
}

struct ObservedTrialPoint: Equatable, Identifiable, Sendable {
    var id: UUID
    var sensitivity: Double
    var cost: Double
    var phase: TrialPhase
}

struct ABAComparisonBar: Equatable, Identifiable, Sendable {
    var id: String { phase.rawValue }
    var phase: TrialPhase
    var title: String
    var meanCost: Double
    var sampleCount: Int
}

struct SessionProgressPoint: Equatable, Identifiable, Sendable {
    var id: UUID
    var date: Date
    var rmse: Double
    var unit: MeasurementUnit
    var exerciseTitle: String
}

enum ChartSeriesBuilder {
    /// Degrees appear only when the series is already calibrated and a valid FOV calibration is supplied.
    static func gatedUnit(series: AimErrorSeries, calibration: AngularCalibration?) -> MeasurementUnit {
        if series.unit == .degrees, calibration?.isValid == true {
            return .degrees
        }
        return .pixels
    }

    static func aimPoints(
        series: AimErrorSeries,
        calibration: AngularCalibration?
    ) -> [AimChartPoint] {
        let unit = gatedUnit(series: series, calibration: calibration)
        let convertFromDegrees = series.unit == .degrees && unit == .pixels
        let scale: Double
        if convertFromDegrees, let calibration, calibration.isValid, calibration.degreesPerPixelX > 0 {
            scale = 1 / calibration.degreesPerPixelX
        } else {
            scale = 1
        }

        return series.timestamps.enumerated().map { index, timestamp in
            let error = index < series.errorMagnitude.count ? series.errorMagnitude[index] * scale : 0
            let velocity = index < series.velocityErrorMagnitude.count ? series.velocityErrorMagnitude[index] * scale : 0
            return AimChartPoint(
                id: index,
                time: timestamp,
                error: error,
                velocity: velocity,
                unit: unit
            )
        }
    }

    static func gaussianProcessCurve(
        process: GaussianProcess,
        bounds: ClosedRange<Double>,
        sampleCount: Int = 41,
        bandSigma: Double = 1.96
    ) -> [GaussianProcessCurvePoint] {
        let count = max(sampleCount, 2)
        let span = bounds.upperBound - bounds.lowerBound
        return (0..<count).map { index in
            let t = Double(index) / Double(count - 1)
            let x = bounds.lowerBound + span * t
            let prediction = process.predict(at: x)
            let sigma = sqrt(max(prediction.variance, 0))
            return GaussianProcessCurvePoint(
                id: index,
                sensitivity: x,
                mean: prediction.mean,
                lower: prediction.mean - bandSigma * sigma,
                upper: prediction.mean + bandSigma * sigma
            )
        }
    }

    static func observedTrials(_ trials: [OptimizationTrial]) -> [ObservedTrialPoint] {
        trials.map {
            ObservedTrialPoint(id: $0.id, sensitivity: $0.sensitivity, cost: $0.cost, phase: $0.phase)
        }
    }

    static func abaComparison(_ trials: [OptimizationTrial]) -> [ABAComparisonBar] {
        let groups: [(TrialPhase, String)] = [
            (.baselineA, "A référence"),
            (.candidateB, "B candidat"),
            (.confirmA, "A confirmation")
        ]
        return groups.map { phase, title in
            let costs = trials.filter { $0.phase == phase }.map(\.cost)
            let mean = costs.isEmpty ? 0 : costs.reduce(0, +) / Double(costs.count)
            return ABAComparisonBar(phase: phase, title: title, meanCost: mean, sampleCount: costs.count)
        }
    }

    static func sessionProgress(_ sessions: [SessionRecord]) -> [SessionProgressPoint] {
        sessions
            .sorted { $0.startedAt < $1.startedAt }
            .map { session in
                SessionProgressPoint(
                    id: session.id,
                    date: session.startedAt,
                    rmse: session.metrics.rmse.value,
                    unit: session.metrics.unit,
                    exerciseTitle: session.exercise.title
                )
            }
    }

    static func mixedUnits(in points: [SessionProgressPoint]) -> Bool {
        Set(points.map(\.unit)).count > 1
    }
}
