import Accelerate
import Foundation

struct AimSample: Equatable, Sendable, Codable {
    var timestamp: TimeInterval
    var crosshair: PixelPoint
    var target: PixelPoint
    var trackingLost: Bool
    var onTarget: Bool
}

struct AimErrorSeries: Equatable, Sendable, Codable {
    var timestamps: [TimeInterval]
    var errorX: [Double]
    var errorY: [Double]
    var errorMagnitude: [Double]
    var velocityErrorMagnitude: [Double]
    var unit: MeasurementUnit
}

struct AimMetricsReport: Equatable, Sendable, Codable {
    var unit: MeasurementUnit
    var rmse: MeasuredValue
    var mae: MeasuredValue
    var maxError: MeasuredValue
    var variance: MeasuredValue
    var standardDeviation: MeasuredValue
    var settlingTime: MeasuredValue
    var meanOvershoot: MeasuredValue
    var trackingLag: MeasuredValue
    var timeOnTargetRate: MeasuredValue
    var acquisitionTime: MeasuredValue
    var rotationRegularity: MeasuredValue
    var sampleCount: Int
    var trackingCoverage: Double
    var reliability: ReliabilityIndicator
}

/// Computes e(t) and e'(t) from observed crosshair and target trajectories.
/// Angular degrees are used only when a valid FOV calibration is supplied.
struct AimMetricsEngine: Sendable {
    var calibration: AngularCalibration?
    var onTargetRadiusPixels: Double = 18
    var settlingBandFraction: Double = 0.1

    func errorSeries(from samples: [AimSample]) -> AimErrorSeries {
        let usable = samples.filter { !$0.trackingLost }
        let unit: MeasurementUnit = (calibration?.isValid == true) ? .degrees : .pixels

        var timestamps: [TimeInterval] = []
        var errorX: [Double] = []
        var errorY: [Double] = []
        var magnitude: [Double] = []

        timestamps.reserveCapacity(usable.count)
        for sample in usable {
            let delta = sample.target - sample.crosshair
            let converted: PixelVector
            if let calibration, calibration.isValid {
                converted = calibration.degrees(fromPixelDelta: delta)
            } else {
                converted = delta
            }
            timestamps.append(sample.timestamp)
            errorX.append(converted.dx)
            errorY.append(converted.dy)
            magnitude.append(converted.magnitude)
        }

        var velocityError: [Double] = Array(repeating: 0, count: usable.count)
        if usable.count >= 2 {
            for index in 1..<usable.count {
                let dt = max(usable[index].timestamp - usable[index - 1].timestamp, 1e-4)
                let targetVelocity = velocity(from: usable[index - 1].target, to: usable[index].target, dt: dt, unit: unit)
                let aimVelocity = velocity(from: usable[index - 1].crosshair, to: usable[index].crosshair, dt: dt, unit: unit)
                velocityError[index] = (targetVelocity - aimVelocity).magnitude
            }
            velocityError[0] = velocityError[1]
        }

        return AimErrorSeries(
            timestamps: timestamps,
            errorX: errorX,
            errorY: errorY,
            errorMagnitude: magnitude,
            velocityErrorMagnitude: velocityError,
            unit: unit
        )
    }

    func report(from samples: [AimSample], timestampRegularity: Double = 1) -> AimMetricsReport {
        let series = errorSeries(from: samples)
        let coverage = samples.isEmpty ? 0 : Double(samples.filter { !$0.trackingLost }.count) / Double(samples.count)
        let reliability = ReliabilityIndicator.from(
            sampleCount: series.errorMagnitude.count,
            trackingCoverage: coverage,
            timestampRegularity: timestampRegularity,
            calibrationAvailable: series.unit == .degrees
        )

        let rmse = rootMeanSquare(series.errorMagnitude)
        let mae = meanAbsolute(series.errorMagnitude)
        let maxError = series.errorMagnitude.max() ?? 0
        let variance = sampleVariance(series.errorMagnitude)
        let std = sqrt(max(variance, 0))
        let settling = settlingTime(series: series)
        let overshoot = meanOvershoot(series: series)
        let lag = trackingLagSeconds(samples: samples.filter { !$0.trackingLost }, unit: series.unit)
        let timeOnTarget = timeOnTargetRate(samples: samples)
        let acquisition = acquisitionTime(samples: samples)
        let regularity = rotationRegularity(samples: samples.filter { !$0.trackingLost })

        func measured(_ value: Double, unit: MeasurementUnit = series.unit) -> MeasuredValue {
            MeasuredValue(value: value, unit: unit, reliability: reliability)
        }

        return AimMetricsReport(
            unit: series.unit,
            rmse: measured(rmse),
            mae: measured(mae),
            maxError: measured(maxError),
            variance: measured(variance),
            standardDeviation: measured(std),
            settlingTime: measured(settling, unit: .seconds),
            meanOvershoot: measured(overshoot),
            trackingLag: measured(lag, unit: .seconds),
            timeOnTargetRate: measured(timeOnTarget, unit: .ratio),
            acquisitionTime: measured(acquisition, unit: .seconds),
            rotationRegularity: measured(regularity, unit: .ratio),
            sampleCount: series.errorMagnitude.count,
            trackingCoverage: coverage,
            reliability: reliability
        )
    }

    func rootMeanSquare(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        var meanSquare = 0.0
        var mutable = values
        vDSP_measqvD(&mutable, 1, &meanSquare, vDSP_Length(values.count))
        return sqrt(meanSquare)
    }

    func meanAbsolute(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        var mean = 0.0
        var mutable = values
        vDSP_meamgvD(&mutable, 1, &mean, vDSP_Length(values.count))
        return mean
    }

    func sampleVariance(_ values: [Double]) -> Double {
        guard values.count >= 2 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let sumSquares = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
        return sumSquares / Double(values.count - 1)
    }

    /// Settling time: first instant after which |e(t)| stays within the settling band until the end.
    func settlingTime(series: AimErrorSeries) -> Double {
        guard let first = series.timestamps.first, series.errorMagnitude.count >= 2 else { return 0 }
        let peak = series.errorMagnitude.max() ?? 0
        let band = max(peak * settlingBandFraction, series.unit == .degrees ? 0.15 : 4)
        var settleIndex = series.errorMagnitude.count - 1
        while settleIndex > 0, series.errorMagnitude[settleIndex] <= band {
            settleIndex -= 1
        }
        if series.errorMagnitude[settleIndex] <= band {
            return 0
        }
        let settledAt = series.timestamps[min(settleIndex + 1, series.timestamps.count - 1)]
        return max(0, settledAt - first)
    }

    func meanOvershoot(series: AimErrorSeries) -> Double {
        guard series.errorX.count >= 3 else { return 0 }
        var overshoots: [Double] = []
        for index in 1..<(series.errorX.count - 1) {
            let previous = series.errorX[index - 1]
            let current = series.errorX[index]
            if previous == 0 { continue }
            if previous.sign != current.sign, abs(current) > 0 {
                overshoots.append(abs(current))
            }
        }
        guard !overshoots.isEmpty else { return 0 }
        return overshoots.reduce(0, +) / Double(overshoots.count)
    }

    /// Tracking lag via discrete cross-correlation of target vs crosshair horizontal positions.
    func trackingLagSeconds(samples: [AimSample], unit: MeasurementUnit) -> Double {
        guard samples.count >= 6 else { return 0 }
        let target = samples.map(\.target.x)
        let aim = samples.map(\.crosshair.x)
        let maxLag = min(12, samples.count / 3)
        var bestLag = 0
        var bestScore = -Double.greatestFiniteMagnitude
        for lag in 0...maxLag {
            var score = 0.0
            var count = 0.0
            for index in lag..<samples.count {
                score += target[index - lag] * aim[index]
                count += 1
            }
            score /= max(count, 1)
            if score > bestScore {
                bestScore = score
                bestLag = lag
            }
        }
        let dt: Double
        if samples.count >= 2 {
            dt = max(samples.last!.timestamp - samples.first!.timestamp, 1e-4) / Double(samples.count - 1)
        } else {
            dt = 0
        }
        _ = unit
        return Double(bestLag) * dt
    }

    func timeOnTargetRate(samples: [AimSample]) -> Double {
        let usable = samples.filter { !$0.trackingLost }
        guard !usable.isEmpty else { return 0 }
        let hits = usable.filter { sample in
            sample.onTarget || sample.crosshair.distance(to: sample.target) <= onTargetRadiusPixels
        }
        return Double(hits.count) / Double(usable.count)
    }

    func acquisitionTime(samples: [AimSample]) -> Double {
        guard let start = samples.first?.timestamp else { return 0 }
        if let hit = samples.first(where: { !$0.trackingLost && ($0.onTarget || $0.crosshair.distance(to: $0.target) <= onTargetRadiusPixels) }) {
            return max(0, hit.timestamp - start)
        }
        return max(0, (samples.last?.timestamp ?? start) - start)
    }

    func rotationRegularity(samples: [AimSample]) -> Double {
        guard samples.count >= 4 else { return 0 }
        var speeds: [Double] = []
        for index in 1..<samples.count {
            let dt = max(samples[index].timestamp - samples[index - 1].timestamp, 1e-4)
            speeds.append(samples[index].crosshair.distance(to: samples[index - 1].crosshair) / dt)
        }
        let mean = speeds.reduce(0, +) / Double(speeds.count)
        guard mean > 1e-6 else { return 1 }
        let variance = sampleVariance(speeds)
        let cv = sqrt(max(variance, 0)) / mean
        return max(0, min(1, 1 - cv))
    }

    private func velocity(from start: PixelPoint, to end: PixelPoint, dt: Double, unit: MeasurementUnit) -> PixelVector {
        let delta = end - start
        let converted: PixelVector
        if unit == .degrees, let calibration, calibration.isValid {
            converted = calibration.degrees(fromPixelDelta: delta)
        } else {
            converted = delta
        }
        return PixelVector(dx: converted.dx / dt, dy: converted.dy / dt)
    }
}

enum DerivedMetricUnit {
    static func formatSeconds(_ value: Double) -> String {
        String(format: "%.3f s", value)
    }

    static func formatRatio(_ value: Double) -> String {
        String(format: "%.1f %%", value * 100)
    }
}
