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
    var errorSeries: AimErrorSeries?

    enum CodingKeys: String, CodingKey {
        case id, startedAt, endedAt, exercise, profileID, sensitivitySnapshot, metrics, source, notes, errorSeries
    }

    init(
        id: UUID,
        startedAt: Date,
        endedAt: Date,
        exercise: ExerciseKind,
        profileID: UUID,
        sensitivitySnapshot: SensitivitySet,
        metrics: AimMetricsReport,
        source: FrameSourceKind,
        notes: String,
        errorSeries: AimErrorSeries? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.exercise = exercise
        self.profileID = profileID
        self.sensitivitySnapshot = sensitivitySnapshot
        self.metrics = metrics
        self.source = source
        self.notes = notes
        self.errorSeries = errorSeries
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        endedAt = try container.decode(Date.self, forKey: .endedAt)
        exercise = try container.decode(ExerciseKind.self, forKey: .exercise)
        profileID = try container.decode(UUID.self, forKey: .profileID)
        sensitivitySnapshot = try container.decode(SensitivitySet.self, forKey: .sensitivitySnapshot)
        metrics = try container.decode(AimMetricsReport.self, forKey: .metrics)
        source = try container.decode(FrameSourceKind.self, forKey: .source)
        notes = try container.decode(String.self, forKey: .notes)
        errorSeries = try container.decodeIfPresent(AimErrorSeries.self, forKey: .errorSeries)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encode(endedAt, forKey: .endedAt)
        try container.encode(exercise, forKey: .exercise)
        try container.encode(profileID, forKey: .profileID)
        try container.encode(sensitivitySnapshot, forKey: .sensitivitySnapshot)
        try container.encode(metrics, forKey: .metrics)
        try container.encode(source, forKey: .source)
        try container.encode(notes, forKey: .notes)
        try container.encodeIfPresent(errorSeries, forKey: .errorSeries)
    }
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

    func exportJSON() throws -> Data {
        let state = try load()
        return try encoder.encode(state)
    }

    func updatePrivacy(_ privacy: PrivacySettings) throws {
        var state = try load()
        state.privacy = privacy
        state.privacy.analyticsEnabled = false
        try save(state)
    }

    var storageDirectory: URL {
        fileURL.deletingLastPathComponent()
    }
}
