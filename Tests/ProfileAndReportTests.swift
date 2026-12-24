import XCTest
@testable import VECTOR

final class ProfileAndReportTests: XCTestCase {
    func testProfileRoundTripAndHistoryDeletion() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let storage = LocalStorage(directory: directory)
        var profile = CODMProfile.makeDefault(name: "Test")
        profile.multiplayer.camera = 220
        let session = SessionRecord(
            id: UUID(),
            startedAt: Date(),
            endedAt: Date(),
            exercise: .flick,
            profileID: profile.id,
            sensitivitySnapshot: profile.multiplayer,
            metrics: AimMetricsEngine().report(from: []),
            source: .synthetic,
            notes: "test"
        )
        try await storage.save(
            PersistedAppState(
                profiles: [profile],
                activeProfileID: profile.id,
                sessions: [session],
                optimizer: .empty,
                privacy: .default
            )
        )

        let loaded = try await storage.load()
        XCTAssertEqual(loaded.profiles.first?.multiplayer.camera, 220)
        XCTAssertEqual(loaded.sessions.count, 1)

        try await storage.deleteHistory()
        let afterDelete = try await storage.load()
        XCTAssertTrue(afterDelete.sessions.isEmpty)
        XCTAssertEqual(afterDelete.profiles.count, 1)
    }

    func testProfileComparisonReportsDeltas() {
        var left = CODMProfile.makeDefault(name: "A")
        var right = CODMProfile.makeDefault(name: "B")
        left.multiplayer.camera = 100
        right.multiplayer.camera = 112
        let comparison = ProfileComparer.compare(left, right, mode: .multiplayer)
        let camera = comparison.deltas.first { $0.key == "camera" }
        XCTAssertEqual(camera?.delta, 12)
    }

    func testJSONAndCSVExportContainUnitsAndNoFakeDegrees() throws {
        let metrics = AimMetricsEngine().report(from: [
            AimSample(timestamp: 0, crosshair: .zero, target: PixelPoint(x: 5, y: 0), trackingLost: false, onTarget: false)
        ])
        XCTAssertEqual(metrics.unit, .pixels)
        let result = ExerciseAnalyzer().analyze(exercise: .horizontalTracking, samples: [
            AimSample(timestamp: 0, crosshair: .zero, target: PixelPoint(x: 5, y: 0), trackingLost: false, onTarget: false)
        ])
        let record = SessionRecord(
            id: UUID(),
            startedAt: Date(timeIntervalSince1970: 0),
            endedAt: Date(timeIntervalSince1970: 2),
            exercise: .horizontalTracking,
            profileID: UUID(),
            sensitivitySnapshot: .default,
            metrics: metrics,
            source: .synthetic,
            notes: ""
        )
        let generator = ReportGenerator()
        let report = generator.makeReport(session: record, result: result, recommendation: nil)
        let json = try generator.jsonData(for: report)
        let jsonText = String(decoding: json, as: UTF8.self)
        XCTAssertTrue(jsonText.contains("pixels"))
        XCTAssertFalse(jsonText.contains("\"unit\" : \"degrees\""))

        let csv = generator.csv(for: [report])
        XCTAssertTrue(csv.contains("rmse"))
        XCTAssertTrue(csv.contains("pixels"))
    }

    func testOCRParserExtractsLabeledValues() {
        let parser = SettingsOCRParser()
        let hits = parser.parse(lines: [
            ("Camera 220", 0.9),
            ("ADS 140", 0.8),
            ("Point rouge 90", 0.85)
        ])
        XCTAssertEqual(hits.first(where: { $0.key == "camera" })?.value, 220)
        XCTAssertEqual(hits.first(where: { $0.key == "ads" })?.value, 140)
        XCTAssertEqual(hits.first(where: { $0.key == "redDotHolographic" })?.value, 90)
    }
}
