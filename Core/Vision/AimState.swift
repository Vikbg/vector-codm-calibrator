import Foundation

enum AimState: String, Equatable, Sendable, Codable, CaseIterable, Identifiable {
    case hipfire
    case ads
    case sniperScope
    case unknown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hipfire: "Hipfire"
        case .ads: "ADS"
        case .sniperScope: "Lunette"
        case .unknown: "Indéterminé"
        }
    }

    /// Official French CODM Multiplayer slider that this aim state primarily informs.
    var sensitivityParameterKey: String {
        switch self {
        case .hipfire: "direction"
        case .ads: "ads"
        case .sniperScope: "sniper"
        case .unknown: "camera"
        }
    }

    var sensitivityParameterLabel: String {
        switch self {
        case .hipfire: "Sensibilité de direction"
        case .ads: "Sensibilité visée"
        case .sniperScope: "Sensibilité lunette de tireur d’élite"
        case .unknown: "Sensibilité de la caméra"
        }
    }
}

struct AimStateObservation: Equatable, Sendable {
    var state: AimState
    var confidence: Double
    var method: String
}
