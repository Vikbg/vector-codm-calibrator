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
        case .distanceAcceleration: "Accélération de distance"
        case .speedAcceleration: "Accélération vitesse"
        case .unknown: "Non renseigné"
        }
    }
}

enum SensitivityChangeTiming: String, CaseIterable, Identifiable, Sendable, Codable {
    case changeAtAimStart
    case changeGraduallyWhileAiming
    case changeAfterAimAnimation
    case unknown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .changeAtAimStart: "Changer au début de la visée"
        case .changeGraduallyWhileAiming: "Changer progressivement en visant"
        case .changeAfterAimAnimation: "Changer après l’animation de visée"
        case .unknown: "Non renseigné"
        }
    }
}

/// Extensible CODM sensitivity set aligned with French Multiplayer labels.
/// Values are player-entered or OCR-parsed; VECTOR never reads CODM files.
struct SensitivitySet: Equatable, Sendable, Codable {
    /// Sensibilité de la caméra (groupe).
    var camera: Double
    /// Sensibilité du tir (groupe).
    var firing: Double
    var direction: Double
    var ads: Double
    var redDotHolographic: Double
    var redDot: Double
    var holographic: Double
    var tactical: Double
    var scope2x: Double
    var scope3x: Double
    var scope4x: Double
    var scope6x: Double
    var scope8x: Double
    var sniper: Double
    var verticalRotation: Double
    var gyroscope: Double
    var gyroscopeCamera: Double
    var gyroscopeFiring: Double
    var gyroscopeADS: Double

    static let `default` = SensitivitySet.viktorMultiplayer

    static let viktorMultiplayer = SensitivitySet(
        camera: 140,
        firing: 90,
        direction: 90,
        ads: 100,
        redDotHolographic: 180,
        redDot: 180,
        holographic: 180,
        tactical: 140,
        scope2x: 120,
        scope3x: 120,
        scope4x: 100,
        scope6x: 60,
        scope8x: 60,
        sniper: 85,
        verticalRotation: 100,
        gyroscope: 0,
        gyroscopeCamera: 0,
        gyroscopeFiring: 0,
        gyroscopeADS: 0
    )

    var labeledValues: [(key: String, label: String, value: Double)] {
        [
            ("camera", "Sensibilité de la caméra", camera),
            ("firing", "Sensibilité du tir", firing),
            ("direction", "Sensibilité de direction", direction),
            ("redDotHolographic", "Sensibilité point rouge/holographique", redDotHolographic),
            ("ads", "Sensibilité visée", ads),
            ("tactical", "Sensibilité lunette tactique", tactical),
            ("sniper", "Sensibilité lunette de tireur d’élite", sniper),
            ("scope3x", "Lunette tactique X3", scope3x),
            ("scope4x", "Lunette tactique X4", scope4x),
            ("scope6x", "Lunette tactique X6", scope6x),
            ("scope8x", "Lunette tactique X8", scope8x),
            ("verticalRotation", "Sensibilité de rotation verticale", verticalRotation),
            ("gyroscope", "Sensibilité du gyroscope", gyroscope)
        ]
    }

    mutating func setValue(_ value: Double, for key: String) {
        switch key {
        case "camera": camera = value
        case "firing": firing = value
        case "direction": direction = value
        case "ads": ads = value
        case "redDotHolographic", "redDot", "holographic":
            redDotHolographic = value
            redDot = value
            holographic = value
        case "tactical": tactical = value
        case "scope2x": scope2x = value
        case "scope3x": scope3x = value
        case "scope4x": scope4x = value
        case "scope6x": scope6x = value
        case "scope8x": scope8x = value
        case "sniper": sniper = value
        case "verticalRotation": verticalRotation = value
        case "gyroscope", "gyroscopeCamera", "gyroscopeFiring", "gyroscopeADS":
            gyroscope = value
            gyroscopeCamera = value
            gyroscopeFiring = value
            gyroscopeADS = value
        default: break
        }
    }

    func value(for key: String) -> Double? {
        switch key {
        case "redDot", "holographic": return redDotHolographic
        case "gyroscopeCamera", "gyroscopeFiring", "gyroscopeADS": return gyroscope
        default: return labeledValues.first(where: { $0.key == key })?.value
        }
    }

    enum CodingKeys: String, CodingKey {
        case camera, firing, direction, ads, redDotHolographic, redDot, holographic
        case tactical, scope2x, scope3x, scope4x, scope6x, scope8x, sniper
        case verticalRotation, gyroscope, gyroscopeCamera, gyroscopeFiring, gyroscopeADS
    }

    init(
        camera: Double,
        firing: Double,
        direction: Double,
        ads: Double,
        redDotHolographic: Double,
        redDot: Double,
        holographic: Double,
        tactical: Double,
        scope2x: Double,
        scope3x: Double,
        scope4x: Double,
        scope6x: Double,
        scope8x: Double,
        sniper: Double,
        verticalRotation: Double,
        gyroscope: Double,
        gyroscopeCamera: Double,
        gyroscopeFiring: Double,
        gyroscopeADS: Double
    ) {
        self.camera = camera
        self.firing = firing
        self.direction = direction
        self.ads = ads
        self.redDotHolographic = redDotHolographic
        self.redDot = redDot
        self.holographic = holographic
        self.tactical = tactical
        self.scope2x = scope2x
        self.scope3x = scope3x
        self.scope4x = scope4x
        self.scope6x = scope6x
        self.scope8x = scope8x
        self.sniper = sniper
        self.verticalRotation = verticalRotation
        self.gyroscope = gyroscope
        self.gyroscopeCamera = gyroscopeCamera
        self.gyroscopeFiring = gyroscopeFiring
        self.gyroscopeADS = gyroscopeADS
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = SensitivitySet.viktorMultiplayer
        camera = try container.decodeIfPresent(Double.self, forKey: .camera) ?? fallback.camera
        firing = try container.decodeIfPresent(Double.self, forKey: .firing) ?? fallback.firing
        ads = try container.decodeIfPresent(Double.self, forKey: .ads) ?? fallback.ads
        redDot = try container.decodeIfPresent(Double.self, forKey: .redDot) ?? fallback.redDot
        holographic = try container.decodeIfPresent(Double.self, forKey: .holographic) ?? fallback.holographic
        redDotHolographic = try container.decodeIfPresent(Double.self, forKey: .redDotHolographic)
            ?? ((redDot + holographic) / 2)
        direction = try container.decodeIfPresent(Double.self, forKey: .direction) ?? camera
        tactical = try container.decodeIfPresent(Double.self, forKey: .tactical) ?? fallback.tactical
        scope2x = try container.decodeIfPresent(Double.self, forKey: .scope2x) ?? fallback.scope2x
        scope3x = try container.decodeIfPresent(Double.self, forKey: .scope3x) ?? fallback.scope3x
        scope4x = try container.decodeIfPresent(Double.self, forKey: .scope4x) ?? fallback.scope4x
        scope6x = try container.decodeIfPresent(Double.self, forKey: .scope6x) ?? fallback.scope6x
        scope8x = try container.decodeIfPresent(Double.self, forKey: .scope8x) ?? fallback.scope8x
        sniper = try container.decodeIfPresent(Double.self, forKey: .sniper) ?? fallback.sniper
        verticalRotation = try container.decodeIfPresent(Double.self, forKey: .verticalRotation) ?? 100
        gyroscopeCamera = try container.decodeIfPresent(Double.self, forKey: .gyroscopeCamera) ?? 0
        gyroscopeFiring = try container.decodeIfPresent(Double.self, forKey: .gyroscopeFiring) ?? gyroscopeCamera
        gyroscopeADS = try container.decodeIfPresent(Double.self, forKey: .gyroscopeADS) ?? gyroscopeCamera
        gyroscope = try container.decodeIfPresent(Double.self, forKey: .gyroscope) ?? gyroscopeCamera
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
    var accelerationValue: Double
    var associateSensitivityWithResolution: Bool
    var sensitivityChangeTiming: SensitivityChangeTiming
    var aimAssistEnabled: Bool
    var gyroscopeEnabled: Bool
    var metadata: WeaponHUDMetadata
    var device: DeviceContext
    var notes: String

    static func makeDefault(name: String = "Profil MJ par défaut (Viktor)") -> CODMProfile {
        viktorMultiplayerDefault(name: name)
    }

    static func viktorMultiplayerDefault(name: String = "Profil MJ par défaut (Viktor)") -> CODMProfile {
        CODMProfile(
            id: UUID(),
            name: name,
            createdAt: Date(),
            updatedAt: Date(),
            playMode: .multiplayer,
            multiplayer: .viktorMultiplayer,
            battleRoyale: .viktorMultiplayer,
            fieldOfView: 70,
            accelerationMode: .speedAcceleration,
            accelerationValue: 246,
            associateSensitivityWithResolution: false,
            sensitivityChangeTiming: .changeAtAimStart,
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
                deviceModel: "iPhone 18 Pro",
                screenWidth: 0,
                screenHeight: 0,
                orientation: "landscape",
                configuredFrameRate: 60,
                graphicsPreset: "Moyen"
            ),
            notes: "Baseline MJ enregistrée : Accélération vitesse 246, gyroscope 0."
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

    enum CodingKeys: String, CodingKey {
        case id, name, createdAt, updatedAt, playMode, multiplayer, battleRoyale
        case fieldOfView, accelerationMode, accelerationValue
        case associateSensitivityWithResolution, sensitivityChangeTiming
        case aimAssistEnabled, gyroscopeEnabled, metadata, device, notes
    }

    init(
        id: UUID,
        name: String,
        createdAt: Date,
        updatedAt: Date,
        playMode: PlayMode,
        multiplayer: SensitivitySet,
        battleRoyale: SensitivitySet,
        fieldOfView: Double,
        accelerationMode: AccelerationMode,
        accelerationValue: Double,
        associateSensitivityWithResolution: Bool,
        sensitivityChangeTiming: SensitivityChangeTiming,
        aimAssistEnabled: Bool,
        gyroscopeEnabled: Bool,
        metadata: WeaponHUDMetadata,
        device: DeviceContext,
        notes: String
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.playMode = playMode
        self.multiplayer = multiplayer
        self.battleRoyale = battleRoyale
        self.fieldOfView = fieldOfView
        self.accelerationMode = accelerationMode
        self.accelerationValue = accelerationValue
        self.associateSensitivityWithResolution = associateSensitivityWithResolution
        self.sensitivityChangeTiming = sensitivityChangeTiming
        self.aimAssistEnabled = aimAssistEnabled
        self.gyroscopeEnabled = gyroscopeEnabled
        self.metadata = metadata
        self.device = device
        self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = CODMProfile.viktorMultiplayerDefault()
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? fallback.name
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        playMode = try container.decodeIfPresent(PlayMode.self, forKey: .playMode) ?? .multiplayer
        multiplayer = try container.decodeIfPresent(SensitivitySet.self, forKey: .multiplayer) ?? fallback.multiplayer
        battleRoyale = try container.decodeIfPresent(SensitivitySet.self, forKey: .battleRoyale) ?? fallback.battleRoyale
        fieldOfView = try container.decodeIfPresent(Double.self, forKey: .fieldOfView) ?? 70
        accelerationMode = try container.decodeIfPresent(AccelerationMode.self, forKey: .accelerationMode) ?? .unknown
        accelerationValue = try container.decodeIfPresent(Double.self, forKey: .accelerationValue) ?? 246
        associateSensitivityWithResolution = try container.decodeIfPresent(Bool.self, forKey: .associateSensitivityWithResolution) ?? false
        sensitivityChangeTiming = try container.decodeIfPresent(SensitivityChangeTiming.self, forKey: .sensitivityChangeTiming) ?? .changeAtAimStart
        aimAssistEnabled = try container.decodeIfPresent(Bool.self, forKey: .aimAssistEnabled) ?? true
        gyroscopeEnabled = try container.decodeIfPresent(Bool.self, forKey: .gyroscopeEnabled) ?? false
        metadata = try container.decodeIfPresent(WeaponHUDMetadata.self, forKey: .metadata) ?? fallback.metadata
        device = try container.decodeIfPresent(DeviceContext.self, forKey: .device) ?? fallback.device
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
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

enum CODMSensitivityChecklist {
    static func text(for profile: CODMProfile) -> String {
        let set = profile.activeSensitivities
        var lines = [
            "VECTOR — checklist de sensibilités CODM",
            "PARAMÈTRES → MODE MJ → SENSIBILITÉ",
            "Profil : \(profile.name)",
            "Mode : \(profile.playMode.title)",
            "FOV : \(Int(profile.fieldOfView))",
            "Les modifications dans CODM restent manuelles. VECTOR ne change aucun réglage du jeu.",
            "",
            "Mode rotation : \(profile.accelerationMode.title)",
            "Valeur d’accélération : \(Int(profile.accelerationValue.rounded()))",
            "Associer la sensibilité à la résolution : \(profile.associateSensitivityWithResolution ? "OUI" : "NON")",
            "Changement de sensibilité : \(profile.sensitivityChangeTiming.title)",
            "",
            "Sensibilité de la caméra : \(Int(set.camera.rounded()))",
            "Sensibilité du tir : \(Int(set.firing.rounded()))"
        ]
        for item in set.labeledValues where item.key != "camera" && item.key != "firing" {
            lines.append("\(item.label) : \(Int(item.value.rounded()))")
        }
        if !profile.gyroscopeEnabled || set.gyroscope <= 0 {
            lines.append("Gyroscope : 0 / désactivé. Aucun réglage gyroscopique n’est à modifier.")
        }
        return lines.joined(separator: "\n")
    }
}
