import Foundation

enum CaptureSessionState: Equatable, Sendable {
    case idle
    case requestingPermission
    case starting
    case capturing
    case paused
    case interrupted(String)
    case stopping
    case importing
    case failed(String)

    var title: String {
        switch self {
        case .idle: "Prêt"
        case .requestingPermission: "Autorisation système"
        case .starting: "Démarrage"
        case .capturing: "Capture active"
        case .paused: "Session en pause"
        case .interrupted: "Capture interrompue"
        case .stopping: "Arrêt"
        case .importing: "Import vidéo"
        case .failed: "Erreur de capture"
        }
    }

    var isCapturing: Bool {
        if case .capturing = self { return true }
        return false
    }

    var isPaused: Bool {
        if case .paused = self { return true }
        return false
    }

    var isBusy: Bool {
        switch self {
        case .requestingPermission, .starting, .capturing, .paused, .stopping, .importing:
            true
        case .idle, .interrupted, .failed:
            false
        }
    }

    var canPause: Bool { isCapturing }
    var canResume: Bool { isPaused }

    var statusMessage: String? {
        switch self {
        case .interrupted(let message), .failed(let message):
            message
        default:
            nil
        }
    }
}
