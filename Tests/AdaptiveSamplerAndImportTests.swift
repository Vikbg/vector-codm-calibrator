import AVFoundation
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
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vector-synth-\(UUID().uuidString).mp4")
        try await writeSyntheticMovie(to: url, frames: SyntheticSequenceFactory.horizontalTracking(count: 8, lagFrames: 0))
        defer { try? FileManager.default.removeItem(at: url) }

        let engine = VideoImportEngine()
        let counter = FrameCounter()
        let summary = try await engine.importVideo(at: url, samplingMode: .highPrecision) { _ in
            await counter.increment()
        }
        let count = await counter.value
        XCTAssertGreaterThan(summary.capturedSampleCount, 0)
        XCTAssertEqual(summary.analyzedSampleCount, count)
    }

    private func writeSyntheticMovie(to url: URL, frames: [PixelFrame]) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: frames[0].width,
            AVVideoHeightKey: frames[0].height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
        )
        guard writer.canAdd(input) else {
            throw NSError(domain: "VECTORTests", code: 4, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter cannot add the video input."])
        }
        writer.add(input)
        guard writer.startWriting() else {
            throw NSError(domain: "VECTORTests", code: 5, userInfo: [NSLocalizedDescriptionKey: writer.error?.localizedDescription ?? "AVAssetWriter failed to start."])
        }
        writer.startSession(atSourceTime: .zero)

        // Polling isReadyForMoreMediaData is not enough: AVAssetWriterInput often stays
        // unready until requestMediaDataWhenReady is used.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let queue = DispatchQueue(label: "vector.tests.asset-writer")
            let state = WriterPumpState()
            input.requestMediaDataWhenReady(on: queue) {
                while input.isReadyForMoreMediaData && state.index < frames.count {
                    let frame = frames[state.index]
                    let time = CMTime(seconds: frame.timestamp, preferredTimescale: 600)
                    guard adaptor.append(frame.buffer, withPresentationTime: time) else {
                        state.finish {
                            continuation.resume(throwing: writer.error ?? NSError(domain: "VECTORTests", code: 6, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter append failed."]))
                        }
                        return
                    }
                    state.index += 1
                }
                if state.index >= frames.count {
                    state.finish {
                        input.markAsFinished()
                        continuation.resume()
                    }
                }
            }
            queue.asyncAfter(deadline: .now() + 8) {
                state.finish {
                    continuation.resume(throwing: NSError(domain: "VECTORTests", code: 2, userInfo: [NSLocalizedDescriptionKey: writer.error?.localizedDescription ?? "AVAssetWriter timed out before becoming ready."]))
                }
            }
        }

        await writer.finishWriting()
        if writer.status != .completed {
            throw NSError(domain: "VECTORTests", code: 1, userInfo: [NSLocalizedDescriptionKey: writer.error?.localizedDescription ?? "writer failed"])
        }
    }
}

private final class WriterPumpState: @unchecked Sendable {
    var index = 0
    private var finished = false
    private let lock = NSLock()

    func finish(_ body: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        body()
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
