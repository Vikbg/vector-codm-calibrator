import CoreML
import XCTest
@testable import VECTOR

final class CoreMLAndBenchmarkTests: XCTestCase {
    func testComputeUnitsAreAllAndNeverClaimManualNeuralEnginePinning() {
        let configuration = CoreMLComputePolicy.makeConfiguration()
        XCTAssertEqual(configuration.computeUnits, .all)
        XCTAssertEqual(CoreMLComputePolicy.computeUnits, .all)
        XCTAssertNotEqual(configuration.computeUnits, .cpuOnly)
        XCTAssertNotEqual(configuration.computeUnits, .cpuAndNeuralEngine)
    }

    func testMissingModelFallsBackToUnavailableDetector() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = CoreMLModelStore(directory: directory)
        let detector = await store.makeDetector()
        XCTAssertEqual(detector.identifier, UnavailableCoreMLDetector().identifier)
        XCTAssertFalse(detector.usesAutomaticDetection)
        let frame = SyntheticSequenceFactory.frame(
            timestamp: 0,
            targetCenter: PixelPoint(x: 40, y: 40),
            crosshair: PixelPoint(x: 80, y: 45)
        )
        let detections = await detector.detect(in: frame)
        XCTAssertTrue(detections.isEmpty)
        let descriptor = await store.descriptor()
        XCTAssertNil(descriptor)
    }

    func testInvalidModelFileIsRejectedAndDoesNotStayInstalled() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let bogus = directory.appendingPathComponent("broken.mlmodelc", isDirectory: true)
        try FileManager.default.createDirectory(at: bogus, withIntermediateDirectories: true)
        try Data("not-a-coreml-model".utf8).write(to: bogus.appendingPathComponent("coremldata.bin"))

        let storeDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = CoreMLModelStore(directory: storeDirectory)
        do {
            _ = try await store.importModel(from: bogus)
            XCTFail("Invalid model should not import")
        } catch {
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }

        let detector = await store.makeDetector()
        XCTAssertEqual(detector.identifier, UnavailableCoreMLDetector().identifier)
        let remaining = await store.installedModelURL()
        XCTAssertNil(remaining)
    }

    func testUnsupportedExtensionIsRejected() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = CoreMLModelStore(directory: directory)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("weights.bin")
        try? Data([0x00, 0x01]).write(to: url)
        do {
            _ = try await store.importModel(from: url)
            XCTFail("Unsupported format should throw")
        } catch let error as CoreMLLoadError {
            XCTAssertEqual(error, .unsupportedFormat("bin"))
        } catch {
            XCTFail("Unexpected error \(error)")
        }
    }

    func testUnloadedCoreMLDetectorReturnsNoTargets() async {
        let detector = CoreMLEnemyDetector.unavailable()
        XCTAssertFalse(detector.isLoaded)
        XCTAssertFalse(detector.usesAutomaticDetection)
        XCTAssertEqual(detector.computeUnits, .all)
        let frame = SyntheticSequenceFactory.frame(
            timestamp: 0,
            targetCenter: PixelPoint(x: 40, y: 40),
            crosshair: PixelPoint(x: 80, y: 45)
        )
        let detections = await detector.detect(in: frame)
        XCTAssertTrue(detections.isEmpty)
        XCTAssertFalse(detector.isGameSpecificModel)
    }

    func testBenchmarkReportsLatencyMemoryAndThermalWithoutAccuracyClaim() async {
        let frames = SyntheticSequenceFactory.horizontalTracking(count: 8, lagFrames: 0)
        let engine = DetectorBenchmarkEngine()
        let blob = await engine.benchmark(detector: ColorBlobDetector(), frames: frames)
        let fallback = await engine.benchmark(detector: UnavailableCoreMLDetector(), frames: frames)

        XCTAssertEqual(blob.frameCount, 8)
        XCTAssertGreaterThan(blob.detectionCount, 0)
        XCTAssertGreaterThanOrEqual(blob.medianLatencyMilliseconds, 0)
        XCTAssertGreaterThanOrEqual(blob.p95LatencyMilliseconds, blob.medianLatencyMilliseconds)
        XCTAssertFalse(blob.thermalStateBefore.isEmpty)
        XCTAssertFalse(blob.thermalStateAfter.isEmpty)
        XCTAssertTrue(blob.notes.contains(where: { $0.contains("exactitude") }))

        XCTAssertEqual(fallback.detectionCount, 0)
        XCTAssertGreaterThanOrEqual(fallback.p95LatencyMilliseconds, 0)
        XCTAssertTrue(fallback.notes.contains(where: { $0.localizedCaseInsensitiveContains("repli") }))
    }

    func testLatencyPercentilesMatchKnownSamples() {
        let values = [1.0, 2.0, 3.0, 4.0, 100.0]
        XCTAssertEqual(LatencyStatistics.median(values), 3.0, accuracy: 0.0001)
        XCTAssertGreaterThan(LatencyStatistics.percentile(values, 0.95), 4.0)
        XCTAssertEqual(LatencyStatistics.percentile([], 0.95), 0)
    }
}
