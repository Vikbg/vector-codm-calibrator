import Foundation

/// Honest label for the detector that actually produced a box.
/// VECTOR never claims a Core ML network ran when only classical CV ran.
enum DetectorProvenance: String, Equatable, Sendable, Codable, CaseIterable {
    case coreML
    case visionCV
    case hybrid
    case manual
    case synthetic
    case unavailable

    var uiLabel: String {
        switch self {
        case .coreML: "Core ML"
        case .visionCV: "Vision CV (Cibles & LEDs)"
        case .hybrid: "Core ML + Vision CV (Cibles & LEDs)"
        case .manual: "Manuel"
        case .synthetic: "Synthétique"
        case .unavailable: "Indisponible"
        }
    }
}

enum DetectedTargetKind: String, Equatable, Sendable, Codable {
    case bullseye
    case redShoulderLED
    case enemyBody
    case fused
    case colorBlob
    case manual
    case unknown
}
