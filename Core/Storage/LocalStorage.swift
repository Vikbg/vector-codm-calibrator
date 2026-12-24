import Foundation

struct PersistedAppState: Equatable, Sendable, Codable {
    var profiles: [CODMProfile]
    var activeProfileID: UUID?
    var sessions: [SessionRecord]
    var optimizer: OptimizerArchive
    var privacy: PrivacySettings

    static let empty = PersistedAppState(
        profiles: [],
        activeProfileID: nil,
        sessions: [],
        optimizer: .empty,
        privacy: .default
    )
}

struct PrivacySettings: Equatable, Sendable, Codable {
    var retainImportedVideo: Bool
    var retainAnalysisFrames: Bool
    var analyticsEnabled: Bool

    static let `default` = PrivacySettings(
        retainImportedVideo: false,
        retainAnalysisFrames: false,
        analyticsEnabled: false
    )
}

struct SessionRecord: Equatable, Identifiable, Sendable, Codable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date
    var exercise: ExerciseKind
    var profileID: UUID
    var sensitivitySnapshot: SensitivitySet
    var metrics: AimMetricsReport
    var source: FrameSourceKind
    var notes: String
}

actor LocalStorage {
    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(directory: URL? = nil) {
        let folder = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("VECTOR", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.fileURL = folder.appendingPathComponent("state.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    func load() throws -> PersistedAppState {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return .empty
        }
        let data = try Data(contentsOf: fileURL)
        return try decoder.decode(PersistedAppState.self, from: data)
    }

    func save(_ state: PersistedAppState) throws {
        let data = try encoder.encode(state)
        try data.write(to: fileURL, options: [.atomic])
    }

    func deleteHistory() throws {
        var state = try load()
        state.sessions = []
        state.optimizer = .empty
        try save(state)
    }

    func deleteAll() throws {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}
