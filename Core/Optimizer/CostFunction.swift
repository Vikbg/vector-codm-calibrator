import Foundation

struct ExerciseWeights: Equatable, Sendable, Codable {
    var horizontalTracking: Double = 1.0
    var verticalTracking: Double = 0.8
    var flick: Double = 1.0
    var microAdjustments: Double = 0.7
    var rotation: Double = 0.6
    var recoil: Double = 0.7
    var adsQuickscope: Double = 0.8
    var gyroscope: Double = 0.5

    func weight(for exercise: ExerciseKind) -> Double {
        switch exercise {
        case .horizontalTracking: horizontalTracking
        case .verticalTracking: verticalTracking
        case .flick: flick
        case .microAdjustments: microAdjustments
        case .rotation180, .rotation360, .rotation720: rotation
        case .recoil: recoil
        case .adsQuickscope: adsQuickscope
        case .gyroscope: gyroscope
        }
    }
}

struct CostFunction: Sendable {
    var weights: ExerciseWeights

    /// J(S) = Σ w_i * normalizedError_i / Σ w_i
    func evaluate(_ results: [ExerciseResult]) -> Double {
        var weighted = 0.0
        var totalWeight = 0.0
        for result in results {
            let weight = max(0, weights.weight(for: result.exercise))
            weighted += weight * result.normalizedCost
            totalWeight += weight
        }
        guard totalWeight > 0 else { return 0 }
        return weighted / totalWeight
    }
}
