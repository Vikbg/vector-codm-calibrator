import Foundation

enum ExerciseKind: String, CaseIterable, Identifiable, Sendable, Codable {
    case horizontalTracking
    case verticalTracking
    case flick
    case microAdjustments
    case rotation180
    case rotation360
    case rotation720
    case recoil
    case adsQuickscope
    case gyroscope

    var id: String { rawValue }

    var title: String {
        switch self {
        case .horizontalTracking: "Tracking horizontal"
        case .verticalTracking: "Tracking vertical"
        case .flick: "Flick"
        case .microAdjustments: "Micro-ajustements"
        case .rotation180: "Rotation 180°"
        case .rotation360: "Rotation 360°"
        case .rotation720: "Rotation 720°"
        case .recoil: "Contrôle du recul"
        case .adsQuickscope: "ADS / Quickscope"
        case .gyroscope: "Gyroscope"
        }
    }

    var summary: String {
        switch self {
        case .horizontalTracking:
            "Suivre une cible latérale et mesurer retard, dépassement et temps sur cible."
        case .verticalTracking:
            "Même protocole sur l’axe vertical pour comparer les deux axes."
        case .flick:
            "Acquisition rapide : temps, erreur finale, dépassement et corrections."
        case .microAdjustments:
            "Stabilité et oscillations autour d’une cible proche."
        case .rotation180, .rotation360, .rotation720:
            "Rotation devant un décor statique. L’angle vient du flux optique, pas du doigt."
        case .recoil:
            "Séparer le déplacement de caméra lié au tir du mouvement volontaire."
        case .adsQuickscope:
            "Transitions hip-fire / ADS. Un tir manqué n’implique pas à lui seul une mauvaise sensibilité."
        case .gyroscope:
            "Relier CoreMotion aux changements visibles. Nécessite un iPhone réel."
        }
    }

    var targetAngleDegrees: Double? {
        switch self {
        case .rotation180: 180
        case .rotation360: 360
        case .rotation720: 720
        default: nil
        }
    }
}
