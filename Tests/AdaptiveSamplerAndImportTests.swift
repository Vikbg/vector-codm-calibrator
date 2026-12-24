import AVFoundation
import CoreVideo
import XCTest
@testable import VECTOR

final class AdaptiveSamplerAndImportTests: XCTestCase {
    func testEconomySamplerKeepsAboutFifteenHertz() {
        var sampler = AdaptiveSampler(targetFramesPerSecond: 15)
        var accepted = 0
        for index in 0..<60 {
            if sampler.shouldAnalyze(timestamp: Double(index) / 60) {
                accepted += 1
            }
        }
        XCTAssertEqual(Double(accepted), 15, accuracy: 1)
        XCTAssertGreaterThan(sampler.rejectedCount, 0)
    }

    func testIrregularTimestampsAreHandled() {
        var sampler = AdaptiveSampler(targetFramesPerSecond: 30)
        XCTAssertTrue(sampler.shouldAnalyze(timestamp: 0))
        XCTAssertFalse(sampler.shouldAnalyze(timestamp: 0.01))
        XCTAssertTrue(sampler.shouldAnalyze(timestamp: 0.05))
        XCTAssertFalse(sampler.shouldAnalyze(timestamp: 0.04))
    }

    func testSyntheticImportUsesSamePipelineContract() async throws {
        let engine = VideoImportEngine()
        let frames = SyntheticSequenceFactory.irregularIntervals()
        let collector = TimestampCollector()
        let summary = try await engine.processSyntheticFrames(frames, samplingMode: .highPrecision) { frame in
            await collector.append(frame.timestamp)
        }
        let received = await collector.values
        XCTAssertEqual(summary.capturedSampleCount, frames.count)
        XCTAssertEqual(summary.analyzedSampleCount, received.count)
        XCTAssertFalse(received.isEmpty)
    }

    func testPauseAndResumeDuringSyntheticImport() async throws {
        let engine = VideoImportEngine()
        let frames = SyntheticSequenceFactory.horizontalTracking(count: 6)
        let counter = FrameCounter()
        let task = Task {
            try await engine.processSyntheticFrames(frames, samplingMode: .highPrecision) { _ in
                await counter.increment()
                // Pause only after the first analyzed frame. Pausing on every callback
                // would re-enter the wait loop after the single resume below and hang.
                if await counter.value == 1 {
                    await engine.pause()
                }
            }
        }

        let deliveredFirstFrame = await waitUntil(timeoutSeconds: 2) {
            await counter.value >= 1
        }
        XCTAssertTrue(deliveredFirstFrame, "Synthetic import never delivered the first frame.")
        let enteredPause = await waitUntil(timeoutSeconds: 2) {
            await engine.isPaused()
        }
        XCTAssertTrue(enteredPause, "Synthetic import never entered the paused state.")
        await engine.resume()

        let summary = try await withTimeout(seconds: 5) {
            try await task.value
        }
        XCTAssertEqual(summary.capturedSampleCount, 6)
        let analyzed = await counter.value
        XCTAssertEqual(analyzed, 6)
    }

    func testVideoImportReadsGeneratedClip() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vector-synth-\(UUID().uuidString).mov")
        let frames = SyntheticSequenceFactory.horizontalTracking(count: 8, lagFrames: 0)
        try await writeSyntheticMovie(to: url, frames: frames)
        defer { try? FileManager.default.removeItem(at: url) }

        let engine = VideoImportEngine()
        let collector = ImportedFrameCollector()
        let summary = try await engine.importVideo(at: url, samplingMode: .highPrecision) { frame in
            await collector.append(frame)
        }
        let imported = await collector.frames
        XCTAssertGreaterThan(summary.capturedSampleCount, 0)
        XCTAssertEqual(summary.analyzedSampleCount, imported.count)
        XCTAssertEqual(imported.first?.width, frames[0].width)
        XCTAssertEqual(imported.first?.height, frames[0].height)
        XCTAssertGreaterThan(summary.duration, 0)
    }

    /// Motion JPEG avoids the simulator H.264 encoder/decoder stall that can block
    /// the first AVAssetWriter/AVAssetReader session for about a minute.
    private func writeSyntheticMovie(to url: URL, frames: [PixelFrame]) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.jpeg,
            AVVideoWidthKey: frames[0].width,
            AVVideoHeightKey: frames[0].height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let receiver = writer.inputPixelBufferReceiver(
            for: input,
            pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: frames[0].width,
                kCVPixelBufferHeightKey as String: frames[0].height
            ]
        )
        try writer.start()
        writer.startSession(atSourceTime: .zero)

        var lastTime = CMTime.zero
        for frame in frames {
            guard let copied = PixelBufferCopy.copy(frame.buffer) else {
                throw NSError(domain: "VECTORTests", code: 7, userInfo: [NSLocalizedDescriptionKey: "Unable to copy a synthetic frame for writing."])
            }
            let time = CMTime(seconds: frame.timestamp, preferredTimescale: 600)
            try await receiver.append(CVReadOnlyPixelBuffer(unsafeBuffer: copied), with: time)
            lastTime = time
        }

        receiver.finish()
        writer.endSession(atSourceTime: lastTime)
        await writer.finishWriting()
        if writer.status != .completed {
            throw NSError(domain: "VECTORTests", code: 1, userInfo: [NSLocalizedDescriptionKey: writer.error?.localizedDescription ?? "writer failed"])
        }
    }
}

private actor TimestampCollector {
    private(set) var values: [TimeInterval] = []

    func append(_ value: TimeInterval) {
        values.append(value)
    }
}

private actor FrameCounter {
    private(set) var value = 0

    func increment() {
        value += 1
    }
}

private actor ImportedFrameCollector {
    struct Snapshot: Sendable {
        var width: Int
        var height: Int
    }

    private(set) var frames: [Snapshot] = []

    func append(_ frame: PixelFrame) {
        frames.append(Snapshot(width: frame.width, height: frame.height))
    }
}

private func waitUntil(timeoutSeconds: TimeInterval, condition: () async -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeoutSeconds)
    while Date() < deadline {
        if await condition() {
            return true
        }
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
    return await condition()
}

private func withTimeout<T: Sendable>(
    seconds: TimeInterval,
    operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask {
            try await operation()
        }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw NSError(domain: "VECTORTests", code: 3, userInfo: [NSLocalizedDescriptionKey: "Timed out after \(seconds)s"])
        }
        let result = try await group.next()!
        group.cancelAll()
        return result
    }
}
