import XCTest
@testable import VECTOR

final class ClipPreviewAndPrivacyTests: XCTestCase {
    func testPreviewExtractorReadsGeneratedClip() async throws {
        let url = try SyntheticClipFixture.url()

        let preview = try await ClipPreviewExtractor.previewFrame(from: url, at: 0)
        XCTAssertEqual(preview.pixelFrame.width, SyntheticClipFixture.width)
        XCTAssertEqual(preview.pixelFrame.height, SyntheticClipFixture.height)
        XCTAssertEqual(preview.image.width, preview.pixelFrame.width)
        XCTAssertEqual(preview.image.height, preview.pixelFrame.height)
    }

    func testLocalExportAndWipeRemoveHistoryAndKeepAnalyticsOff() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let storage = LocalStorage(directory: directory)
        var profile = CODMProfile.makeDefault(name: "Export")
        profile.device.screenWidth = 0
        try await storage.save(
            PersistedAppState(
                profiles: [profile],
                activeProfileID: profile.id,
                sessions: [],
                optimizer: .empty,
                privacy: PrivacySettings(retainImportedVideo: true, retainAnalysisFrames: false, analyticsEnabled: true)
            )
        )

        try await storage.updatePrivacy(
            PrivacySettings(retainImportedVideo: false, retainAnalysisFrames: false, analyticsEnabled: true)
        )
        let updated = try await storage.load()
        XCTAssertFalse(updated.privacy.analyticsEnabled)
        XCTAssertFalse(updated.privacy.retainImportedVideo)

        let exported = try await storage.exportJSON()
        XCTAssertFalse(exported.isEmpty)
        let text = String(decoding: exported, as: UTF8.self)
        XCTAssertTrue(text.contains("Export"))

        try await storage.deleteAll()
        let wiped = try await storage.load()
        XCTAssertTrue(wiped.profiles.isEmpty)
        XCTAssertTrue(wiped.sessions.isEmpty)
    }

    func testSessionProgressKeepsPixelUnitsWithoutCalibration() {
        let metrics = AimMetricsEngine().report(from: [
            AimSample(timestamp: 0, crosshair: .zero, target: PixelPoint(x: 5, y: 0), trackingLost: false, onTarget: false)
        ])
        XCTAssertEqual(metrics.unit, .pixels)
        let record = SessionRecord(
            id: UUID(),
            startedAt: Date(timeIntervalSince1970: 10),
            endedAt: Date(timeIntervalSince1970: 12),
            exercise: .horizontalTracking,
            profileID: UUID(),
            sensitivitySnapshot: .default,
            metrics: metrics,
            source: .synthetic,
            notes: ""
        )
        let points = ChartSeriesBuilder.sessionProgress([record])
        XCTAssertEqual(points.first?.unit, .pixels)
        XCTAssertFalse(ChartSeriesBuilder.mixedUnits(in: points))
    }
}
