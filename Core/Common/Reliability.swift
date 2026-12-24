import Foundation

enum ReliabilityLevel: String, Equatable, Sendable, Codable, CaseIterable {
    case insufficient
    case low
    case moderate
    case high

    var title: String {
        switch self {
        case .insufficient: "Insuffisant"
        case .low: "Faible"
        case .moderate: "Modéré"
        case .high: "Élevé"
        }
    }
}

struct ReliabilityIndicator: Equatable, Sendable, Codable {
    var level: ReliabilityLevel
    var score: Double
    var sampleCount: Int
    var notes: [String]

    static func from(
        sampleCount: Int,
        trackingCoverage: Double,
        timestampRegularity: Double,
        calibrationAvailable: Bool
    ) -> ReliabilityIndicator {
        var notes: [String] = []
        var score = 0.0

        if sampleCount < 8 {
            notes.append("Trop peu d’échantillons pour une estimation stable.")
        } else if sampleCount < 30 {
            score += 0.25
            notes.append("Nombre d’échantillons limité.")
        } else {
            score += 0.40
        }

        let coverage = min(max(trackingCoverage, 0), 1)
        score += 0.30 * coverage
        if coverage < 0.7 {
            notes.append("Couverture de suivi incomplète.")
        }

        let regularity = min(max(timestampRegularity, 0), 1)
        score += 0.15 * regularity
        if regularity < 0.7 {
            notes.append("Intervalles d’images irréguliers.")
        }

        if calibrationAvailable {
            score += 0.15
        } else {
            notes.append("Calibration angulaire absente : les valeurs restent en pixels.")
        }

        let level: ReliabilityLevel
        switch score {
        case ..<0.35: level = .insufficient
        case ..<0.55: level = .low
        case ..<0.80: level = .moderate
        default: level = .high
        }

        return ReliabilityIndicator(
            level: level,
            score: min(max(score, 0), 1),
            sampleCount: sampleCount,
            notes: notes
        )
    }
}

struct MeasuredValue: Equatable, Sendable, Codable {
    var value: Double
    var unit: MeasurementUnit
    var reliability: ReliabilityIndicator

    var formatted: String {
        String(format: "%.3f %@", value, unit.symbol)
    }
}
