import Foundation

struct ExerciseResult: Equatable, Sendable, Codable {
    var exercise: ExerciseKind
    var metrics: AimMetricsReport
    var axisBias: Double
    var directionChangeRecovery: Double
    var correctionCount: Int
    var estimatedRotationDegrees: Double?
    var rotationErrorDegrees: Double?
    var notes: [String]
    var normalizedCost: Double
}

struct ExerciseAnalyzer: Sendable {
    var metricsEngine = AimMetricsEngine()

    func analyze(
        exercise: ExerciseKind,
        samples: [AimSample],
        cameraYawDegrees: [Double] = [],
        gyroSamples: [GyroSample] = [],
        timestampRegularity: Double = 1
    ) -> ExerciseResult {
        let metrics = metricsEngine.report(from: samples, timestampRegularity: timestampRegularity)
        var notes: [String] = [
            "Les mesures décrivent uniquement le comportement observable à l’écran.",
            "VECTOR n’accède pas aux événements tactiles reçus par CODM."
        ]

        let axisBias = axisBias(samples: samples, exercise: exercise)
        let recovery = directionChangeRecovery(samples: samples)
        let corrections = correctionCount(samples: samples)
        var estimatedRotation: Double?
        var rotationError: Double?

        switch exercise {
        case .horizontalTracking:
            notes.append("Le retard de suivi horizontal est estimé par corrélation croisée cible/réticule.")
        case .verticalTracking:
            notes.append("Comparer ce résultat au tracking horizontal du même profil.")
        case .flick:
            notes.append("Le temps d’acquisition et le nombre de corrections sont des observables, pas une preuve de sensibilité unique.")
        case .microAdjustments:
            notes.append("Une variance élevée autour de la cible indique des oscillations, pas nécessairement une sensibilité trop haute.")
        case .rotation180, .rotation360, .rotation720:
            if metrics.unit == .degrees, let target = exercise.targetAngleDegrees {
                let traveled = cameraYawDegrees.reduce(0, +)
                estimatedRotation = traveled
                rotationError = traveled - target
                notes.append("Angle estimé à partir du mouvement de caméra calibré.")
            } else {
                notes.append("Sans calibration FOV, la rotation reste en pixels et n’est pas présentée en degrés.")
            }
        case .recoil:
            notes.append("Le recul est inféré du mouvement vertical de caméra pendant une séquence de tir visible; la dispersion de l’arme n’est pas mesurée.")
        case .adsQuickscope:
            notes.append("Un tir manqué peut venir de la dispersion, de l’animation ou du timing, pas seulement de la sensibilité.")
        case .gyroscope:
            if gyroSamples.isEmpty {
                notes.append("Aucun échantillon CoreMotion : exercice gyroscopique non mesuré.")
            } else {
                notes.append("Corrélation gyro/caméra calculée localement sur \(gyroSamples.count) échantillons.")
            }
        }

        if metrics.unit == .pixels {
            notes.append("Unité actuelle : pixels. Aucune conversion en degrés n’est affichée.")
        }

        let cost = normalizedCost(metrics: metrics, exercise: exercise, rotationError: rotationError)
        return ExerciseResult(
            exercise: exercise,
            metrics: metrics,
            axisBias: axisBias,
            directionChangeRecovery: recovery,
            correctionCount: corrections,
            estimatedRotationDegrees: estimatedRotation,
            rotationErrorDegrees: rotationError,
            notes: notes,
            normalizedCost: cost
        )
    }

    private func axisBias(samples: [AimSample], exercise: ExerciseKind) -> Double {
        let usable = samples.filter { !$0.trackingLost }
        guard !usable.isEmpty else { return 0 }
        let meanX = usable.map { abs($0.target.x - $0.crosshair.x) }.reduce(0, +) / Double(usable.count)
        let meanY = usable.map { abs($0.target.y - $0.crosshair.y) }.reduce(0, +) / Double(usable.count)
        switch exercise {
        case .verticalTracking:
            return meanY - meanX
        default:
            return meanX - meanY
        }
    }

    private func directionChangeRecovery(samples: [AimSample]) -> Double {
        let usable = samples.filter { !$0.trackingLost }
        guard usable.count >= 5 else { return 0 }
        var recoveries: [Double] = []
        for index in 2..<usable.count {
            let previous = usable[index - 1].target.x - usable[index - 2].target.x
            let current = usable[index].target.x - usable[index - 1].target.x
            if previous * current < 0 {
                recoveries.append(usable[index].crosshair.distance(to: usable[index].target))
            }
        }
        guard !recoveries.isEmpty else { return 0 }
        return recoveries.reduce(0, +) / Double(recoveries.count)
    }

    private func correctionCount(samples: [AimSample]) -> Int {
        let usable = samples.filter { !$0.trackingLost }
        guard usable.count >= 3 else { return 0 }
        var count = 0
        for index in 2..<usable.count {
            let previous = usable[index - 1].crosshair.x - usable[index - 2].crosshair.x
            let current = usable[index].crosshair.x - usable[index - 1].crosshair.x
            if previous * current < 0, abs(current) > 1.5 {
                count += 1
            }
        }
        return count
    }

    private func normalizedCost(metrics: AimMetricsReport, exercise: ExerciseKind, rotationError: Double?) -> Double {
        let scale = metrics.unit == .degrees ? 8.0 : 80.0
        var cost = min(1.5, metrics.rmse.value / scale)
        cost += (1 - metrics.timeOnTargetRate.value) * 0.5
        if exercise == .flick {
            cost += min(1, metrics.acquisitionTime.value / 1.2) * 0.4
        }
        if let rotationError {
            cost += min(1, abs(rotationError) / 25)
        }
        return cost
    }
}
