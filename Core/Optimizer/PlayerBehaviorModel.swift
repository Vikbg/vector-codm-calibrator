import Foundation

struct PlayerBehaviorModel: Equatable, Sendable, Codable {
    var sessionCount: Int = 0
    var meanTrackingLag: Double = 0
    var meanOvershoot: Double = 0
    var meanVariance: Double = 0
    var horizontalError: Double = 0
    var verticalError: Double = 0
    var flickAcquisition: Double = 0
    var opticPerformance: [String: Double] = [:]
    var modePerformance: [String: Double] = [:]

    mutating func update(with result: ExerciseResult, optic: String, mode: PlayMode) {
        sessionCount += 1
        let n = Double(sessionCount)
        meanTrackingLag = runningMean(meanTrackingLag, result.metrics.trackingLag.value, n)
        meanOvershoot = runningMean(meanOvershoot, result.metrics.meanOvershoot.value, n)
        meanVariance = runningMean(meanVariance, result.metrics.variance.value, n)
        if result.exercise == .horizontalTracking {
            horizontalError = runningMean(horizontalError, result.metrics.rmse.value, n)
        }
        if result.exercise == .verticalTracking {
            verticalError = runningMean(verticalError, result.metrics.rmse.value, n)
        }
        if result.exercise == .flick {
            flickAcquisition = runningMean(flickAcquisition, result.metrics.acquisitionTime.value, n)
        }
        opticPerformance[optic] = runningMean(opticPerformance[optic] ?? result.normalizedCost, result.normalizedCost, n)
        modePerformance[mode.rawValue] = runningMean(modePerformance[mode.rawValue] ?? result.normalizedCost, result.normalizedCost, n)
    }

    private func runningMean(_ previous: Double, _ sample: Double, _ n: Double) -> Double {
        previous + (sample - previous) / n
    }
}
