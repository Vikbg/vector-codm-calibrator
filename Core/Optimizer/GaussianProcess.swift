import Accelerate
import Foundation

struct GaussianProcessObservation: Equatable, Sendable, Codable {
    var x: Double
    var y: Double
    var noise: Double
}

struct GaussianProcessPrediction: Equatable, Sendable {
    var mean: Double
    var variance: Double
}

/// 1-D Gaussian process with an RBF kernel. Used to model noisy sensitivity trials.
struct GaussianProcess: Sendable {
    var lengthScale: Double
    var signalVariance: Double
    var defaultNoise: Double
    private(set) var observations: [GaussianProcessObservation] = []

    init(lengthScale: Double = 18, signalVariance: Double = 1, defaultNoise: Double = 0.08) {
        self.lengthScale = max(lengthScale, 1e-3)
        self.signalVariance = max(signalVariance, 1e-6)
        self.defaultNoise = max(defaultNoise, 1e-6)
    }

    mutating func add(_ observation: GaussianProcessObservation) {
        observations.append(observation)
    }

    mutating func reset() {
        observations.removeAll()
    }

    func predict(at x: Double) -> GaussianProcessPrediction {
        guard !observations.isEmpty else {
            return GaussianProcessPrediction(mean: 0, variance: signalVariance)
        }

        let n = observations.count
        var kernel = [Double](repeating: 0, count: n * n)
        for i in 0..<n {
            for j in 0..<n {
                kernel[i * n + j] = rbf(observations[i].x, observations[j].x)
            }
            kernel[i * n + i] += max(observations[i].noise, defaultNoise)
        }

        guard let inverse = invertSPD(kernel, n: n) else {
            let mean = observations.map(\.y).reduce(0, +) / Double(n)
            return GaussianProcessPrediction(mean: mean, variance: signalVariance)
        }

        var kStar = [Double](repeating: 0, count: n)
        for i in 0..<n {
            kStar[i] = rbf(x, observations[i].x)
        }

        var alpha = [Double](repeating: 0, count: n)
        for i in 0..<n {
            var sum = 0.0
            for j in 0..<n {
                sum += inverse[i * n + j] * observations[j].y
            }
            alpha[i] = sum
        }

        var mean = 0.0
        vDSP_dotprD(kStar, 1, alpha, 1, &mean, vDSP_Length(n))

        var solved = [Double](repeating: 0, count: n)
        for i in 0..<n {
            var sum = 0.0
            for j in 0..<n {
                sum += inverse[i * n + j] * kStar[j]
            }
            solved[i] = sum
        }
        var projected = 0.0
        vDSP_dotprD(kStar, 1, solved, 1, &projected, vDSP_Length(n))
        let variance = max(1e-9, signalVariance - projected)
        return GaussianProcessPrediction(mean: mean, variance: variance)
    }

    /// Expected improvement for minimization of a noisy cost.
    func expectedImprovement(at x: Double, bestObserved: Double, xi: Double = 0.01) -> Double {
        let prediction = predict(at: x)
        let sigma = sqrt(prediction.variance)
        guard sigma > 1e-9 else { return 0 }
        let improvement = bestObserved - prediction.mean - xi
        let z = improvement / sigma
        return improvement * standardNormalCDF(z) + sigma * standardNormalPDF(z)
    }

    func upperConfidenceBound(at x: Double, kappa: Double = 1.6) -> Double {
        let prediction = predict(at: x)
        // For minimization, a lower UCB is better; return the optimistic cost.
        return prediction.mean - kappa * sqrt(prediction.variance)
    }

    private func rbf(_ a: Double, _ b: Double) -> Double {
        let d = a - b
        return signalVariance * exp(-(d * d) / (2 * lengthScale * lengthScale))
    }

    private func invertSPD(_ matrix: [Double], n: Int) -> [Double]? {
        var a = matrix
        var inverse = [Double](repeating: 0, count: n * n)
        for i in 0..<n {
            inverse[i * n + i] = 1
        }

        for column in 0..<n {
            var pivot = column
            var pivotValue = abs(a[column * n + column])
            for row in (column + 1)..<n {
                let value = abs(a[row * n + column])
                if value > pivotValue {
                    pivot = row
                    pivotValue = value
                }
            }
            guard pivotValue > 1e-12 else { return nil }
            if pivot != column {
                for j in 0..<n {
                    a.swapAt(column * n + j, pivot * n + j)
                    inverse.swapAt(column * n + j, pivot * n + j)
                }
            }

            let diagonal = a[column * n + column]
            for j in 0..<n {
                a[column * n + j] /= diagonal
                inverse[column * n + j] /= diagonal
            }

            for row in 0..<n where row != column {
                let factor = a[row * n + column]
                for j in 0..<n {
                    a[row * n + j] -= factor * a[column * n + j]
                    inverse[row * n + j] -= factor * inverse[column * n + j]
                }
            }
        }
        return inverse
    }

    private func standardNormalPDF(_ z: Double) -> Double {
        exp(-0.5 * z * z) / sqrt(2 * Double.pi)
    }

    private func standardNormalCDF(_ z: Double) -> Double {
        0.5 * (1 + erf(z / sqrt(2)))
    }
}
