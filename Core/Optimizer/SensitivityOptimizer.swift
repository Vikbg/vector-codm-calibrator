import Foundation

enum TrialPhase: String, Sendable, Codable {
    case baselineA
    case candidateB
    case confirmA
}

struct OptimizationTrial: Equatable, Identifiable, Sendable, Codable {
    var id: UUID
    var date: Date
    var parameterKey: String
    var sensitivity: Double
    var cost: Double
    var noise: Double
    var phase: TrialPhase
    var exercise: ExerciseKind
}

struct SensitivityRecommendation: Equatable, Sendable, Codable {
    var parameterKey: String
    var parameterLabel: String
    var oldValue: Double
    var proposedValue: Double
    var reason: String
    var confidence: Double
    var checklistCopied: Bool
    var appliedInGame: Bool
}

struct OptimizerArchive: Equatable, Sendable, Codable {
    var trials: [OptimizationTrial]
    var recommendations: [SensitivityRecommendation]
    var behavior: PlayerBehaviorModel
    var weights: ExerciseWeights
    var bounds: ClosedRange<Double>

    static let empty = OptimizerArchive(
        trials: [],
        recommendations: [],
        behavior: PlayerBehaviorModel(),
        weights: ExerciseWeights(),
        bounds: 1...400
    )

    enum CodingKeys: String, CodingKey {
        case trials, recommendations, behavior, weights, lowerBound, upperBound
    }

    init(
        trials: [OptimizationTrial],
        recommendations: [SensitivityRecommendation],
        behavior: PlayerBehaviorModel,
        weights: ExerciseWeights,
        bounds: ClosedRange<Double>
    ) {
        self.trials = trials
        self.recommendations = recommendations
        self.behavior = behavior
        self.weights = weights
        self.bounds = bounds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trials = try container.decode([OptimizationTrial].self, forKey: .trials)
        recommendations = try container.decode([SensitivityRecommendation].self, forKey: .recommendations)
        behavior = try container.decode(PlayerBehaviorModel.self, forKey: .behavior)
        weights = try container.decode(ExerciseWeights.self, forKey: .weights)
        let lower = try container.decode(Double.self, forKey: .lowerBound)
        let upper = try container.decode(Double.self, forKey: .upperBound)
        bounds = lower...upper
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(trials, forKey: .trials)
        try container.encode(recommendations, forKey: .recommendations)
        try container.encode(behavior, forKey: .behavior)
        try container.encode(weights, forKey: .weights)
        try container.encode(bounds.lowerBound, forKey: .lowerBound)
        try container.encode(bounds.upperBound, forKey: .upperBound)
    }
}

struct SensitivityOptimizer: Sendable {
    var process: GaussianProcess
    var costFunction: CostFunction
    var bounds: ClosedRange<Double>
    var minimumTrialsBeforeRecommendation = 3

    init(
        weights: ExerciseWeights = ExerciseWeights(),
        bounds: ClosedRange<Double> = 1...400
    ) {
        self.process = GaussianProcess()
        self.costFunction = CostFunction(weights: weights)
        self.bounds = bounds
    }

    mutating func record(trial: OptimizationTrial) {
        process.add(GaussianProcessObservation(x: trial.sensitivity, y: trial.cost, noise: max(trial.noise, 0.02)))
        adaptBounds(using: trial)
    }

    func nextCandidate(current: Double) -> Double {
        guard process.observations.count >= 1 else { return current }
        let best = process.observations.map(\.y).min() ?? 0
        var bestX = current
        var bestEI = -Double.greatestFiniteMagnitude
        let step = max(2, (bounds.upperBound - bounds.lowerBound) / 80)
        var x = bounds.lowerBound
        while x <= bounds.upperBound {
            let ei = process.expectedImprovement(at: x, bestObserved: best)
            if ei > bestEI {
                bestEI = ei
                bestX = x
            }
            x += step
        }
        return min(max(bestX.rounded(), bounds.lowerBound), bounds.upperBound)
    }

    func recommend(
        parameterKey: String,
        parameterLabel: String,
        currentValue: Double,
        latestResults: [ExerciseResult],
        trials: [OptimizationTrial]
    ) -> SensitivityRecommendation? {
        guard trials.count >= minimumTrialsBeforeRecommendation else { return nil }
        let aba = abaAssessment(trials: trials)
        guard aba.ready else { return nil }

        let proposed = nextCandidate(current: currentValue)
        let delta = proposed - currentValue
        guard abs(delta) >= 1 else { return nil }

        let cost = costFunction.evaluate(latestResults)
        let prediction = process.predict(at: proposed)
        let confidence = max(0, min(1, aba.confidence * (1 - min(prediction.variance, 1))))

        let direction: String
        if delta > 0 {
            direction = "Les essais indiquent un retard ou une sous-rotation compatible avec une sensibilité trop basse."
        } else {
            direction = "Les essais indiquent un dépassement ou des oscillations compatibles avec une sensibilité trop haute."
        }

        let reason = """
        \(direction) Coût multiobjectif actuel J(S)=\(String(format: "%.3f", cost)). \
        Proposition issue d’un processus gaussien (Expected Improvement), pas d’une simple proportion. \
        Protocole A/B/A : \(aba.summary)
        """

        return SensitivityRecommendation(
            parameterKey: parameterKey,
            parameterLabel: parameterLabel,
            oldValue: currentValue,
            proposedValue: proposed,
            reason: reason,
            confidence: confidence,
            checklistCopied: false,
            appliedInGame: false
        )
    }

    func abaAssessment(trials: [OptimizationTrial]) -> (ready: Bool, confidence: Double, summary: String) {
        let baseline = trials.filter { $0.phase == .baselineA || $0.phase == .confirmA }.map(\.cost)
        let candidate = trials.filter { $0.phase == .candidateB }.map(\.cost)
        guard baseline.count >= 2, candidate.count >= 1 else {
            return (false, 0.2, "Il faut au moins deux mesures de référence et un essai candidat.")
        }
        let baselineMean = baseline.reduce(0, +) / Double(baseline.count)
        let candidateMean = candidate.reduce(0, +) / Double(candidate.count)
        let baselineSpread = standardDeviation(baseline)
        let improvement = baselineMean - candidateMean
        let reliable = improvement > max(0.03, baselineSpread)
        let confidence = max(0, min(1, improvement / max(baselineMean, 0.05)))
        if reliable {
            return (true, confidence, "Le candidat améliore la référence au-delà de la dispersion observée.")
        }
        return (false, confidence, "L’amélioration n’est pas encore assez fiable par rapport au bruit.")
    }

    private mutating func adaptBounds(using trial: OptimizationTrial) {
        if trial.sensitivity <= bounds.lowerBound + 2 {
            bounds = max(1, bounds.lowerBound - 10)...bounds.upperBound
        }
        if trial.sensitivity >= bounds.upperBound - 2 {
            bounds = bounds.lowerBound...min(800, bounds.upperBound + 10)
        }
        if trial.noise > 0.25 {
            process.defaultNoise = min(0.4, process.defaultNoise + 0.02)
        }
    }

    private func standardDeviation(_ values: [Double]) -> Double {
        guard values.count >= 2 else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)
        return sqrt(variance)
    }
}
