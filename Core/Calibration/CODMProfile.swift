import Foundation

enum PlayMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case multiplayer
    case battleRoyale

    var id: String { rawValue }

    var title: String {
        switch self {
        case .multiplayer: "Multijoueur"
        case .battleRoyale: "Battle Royale"
        }
    }
}

enum AccelerationMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case fixedSpeed
    case distanceAcceleration
    case speedAcceleration
    case unknown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fixedSpeed: "Vitesse fixe"
        case .distanceAcceleration: "Accélération selon la distance"
        case .speedAcceleration: "Accélération selon la vitesse"
        case .unknown: "Non renseigné"
        }
    }
}

/// Extensible CODM sensitivity set. Values are player-entered or OCR-parsed; VECTOR never reads CODM files.
struct SensitivitySet: Equatable, Sendable, Codable {
    var camera: Double
    var firing: Double
    var ads: Double
    var redDot: Double
    var holographic: Double
    var tactical: Double
    var scope2x: Double
    var scope3x: Double
    var scope4x: Double
    var scope6x: Double
    var scope8x: Double
    var sniper: Double
    var gyroscopeCamera: Double
    var gyroscopeFiring: Double
    var gyroscopeADS: Double

    static let `default` = SensitivitySet(
        camera: 100,
        firing: 100,
        ads: 80,
        redDot: 70,
        holographic: 70,
        tactical: 60,
        scope2x: 55,
        scope3x: 50,
        scope4x: 45,
        scope6x: 40,
        scope8x: 35,
        sniper: 30,
        gyroscopeCamera: 100,
        gyroscopeFiring: 100,
        gyroscopeADS: 80
    )

    var labeledValues: [(key: String, label: String, value: Double)] {
        [
            ("camera", "Caméra", camera),
            ("firing", "Tir", firing),
            ("ads", "ADS", ads),
            ("redDot", "Point rouge", redDot),
            ("holographic", "Holographique", holographic),
            ("tactical", "Tactique", tactical),
            ("scope2x", "2x", scope2x),
            ("scope3x", "3x", scope3x),
            ("scope4x", "4x", scope4x),
            ("scope6x", "6x", scope6x),
            ("scope8x", "8x", scope8x),
            ("sniper", "Sniper", sniper),
            ("gyroscopeCamera", "Gyro caméra", gyroscopeCamera),
            ("gyroscopeFiring", "Gyro tir", gyroscopeFiring),
            ("gyroscopeADS", "Gyro ADS", gyroscopeADS)
        ]
    }

    mutating func setValue(_ value: Double, for key: String) {
        switch key {
        case "camera": camera = value
        case "firing": firing = value
        case "ads": ads = value
        case "redDot": redDot = value
        case "holographic": holographic = value
        case "tactical": tactical = value
        case "scope2x": scope2x = value
        case "scope3x": scope3x = value
        case "scope4x": scope4x = value
        case "scope6x": scope6x = value
        case "scope8x": scope8x = value
        case "sniper": sniper = value
        case "gyroscopeCamera": gyroscopeCamera = value
        case "gyroscopeFiring": gyroscopeFiring = value
        case "gyroscopeADS": gyroscopeADS = value
        default: break
        }
    }

    func value(for key: String) -> Double? {
        labeledValues.first(where: { $0.key == key })?.value
    }
}

struct WeaponHUDMetadata: Equatable, Sendable, Codable {
    var weaponName: String
    var opticName: String
    var hudLayoutName: String
    var fingerCount: Int
    var controlType: String
}

struct DeviceContext: Equatable, Sendable, Codable {
    var deviceModel: String
    var screenWidth: Double
    var screenHeight: Double
    var orientation: String
    var configuredFrameRate: Int
    var graphicsPreset: String
}

struct CODMProfile: Equatable, Identifiable, Sendable, Codable {
    var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var playMode: PlayMode
    var multiplayer: SensitivitySet
    var battleRoyale: SensitivitySet
    var fieldOfView: Double
    var accelerationMode: AccelerationMode
    var aimAssistEnabled: Bool
    var gyroscopeEnabled: Bool
    var metadata: WeaponHUDMetadata
    var device: DeviceContext
    var notes: String

    static func makeDefault(name: String = "Profil principal") -> CODMProfile {
        CODMProfile(
            id: UUID(),
            name: name,
            createdAt: Date(),
            updatedAt: Date(),
            playMode: .multiplayer,
            multiplayer: .default,
            battleRoyale: .default,
            fieldOfView: 70,
            accelerationMode: .unknown,
            aimAssistEnabled: true,
            gyroscopeEnabled: false,
            metadata: WeaponHUDMetadata(
                weaponName: "Non renseignée",
                opticName: "Viseur standard",
                hudLayoutName: "HUD par défaut",
                fingerCount: 4,
                controlType: "Tactile"
            ),
            device: DeviceContext(
                deviceModel: "iPhone",
                screenWidth: 0,
                screenHeight: 0,
                orientation: "landscape",
                configuredFrameRate: 60,
                graphicsPreset: "Non renseigné"
            ),
            notes: ""
        )
    }

    var activeSensitivities: SensitivitySet {
        get { playMode == .multiplayer ? multiplayer : battleRoyale }
        set {
            if playMode == .multiplayer {
                multiplayer = newValue
            } else {
                battleRoyale = newValue
            }
        }
    }
}

struct ProfileComparison: Equatable, Sendable {
    var leftName: String
    var rightName: String
    var deltas: [(key: String, label: String, left: Double, right: Double, delta: Double)]

    static func == (lhs: ProfileComparison, rhs: ProfileComparison) -> Bool {
        lhs.leftName == rhs.leftName && lhs.rightName == rhs.rightName
            && lhs.deltas.map(\.key) == rhs.deltas.map(\.key)
            && lhs.deltas.map(\.delta) == rhs.deltas.map(\.delta)
    }
}

enum ProfileComparer {
    static func compare(_ left: CODMProfile, _ right: CODMProfile, mode: PlayMode) -> ProfileComparison {
        let leftSet = mode == .multiplayer ? left.multiplayer : left.battleRoyale
        let rightSet = mode == .multiplayer ? right.multiplayer : right.battleRoyale
        let deltas = leftSet.labeledValues.map { item in
            let rightValue = rightSet.value(for: item.key) ?? item.value
            return (item.key, item.label, item.value, rightValue, rightValue - item.value)
        }
        return ProfileComparison(leftName: left.name, rightName: right.name, deltas: deltas)
    }
}
