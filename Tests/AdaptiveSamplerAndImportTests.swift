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
        var received: [TimeInterval] = []
        let summary = try await engine.processSyntheticFrames(frames, samplingMode: .highPrecision) { frame in
            received.append(frame.timestamp)
        }
        XCTAssertEqual(summary.capturedSampleCount, frames.count)
        XCTAssertEqual(summary.analyzedSampleCount, received.count)
        XCTAssertFalse(received.isEmpty)
    }

    func testPauseAndResumeDuringSyntheticImport() async throws {
        let engine = VideoImportEngine()
        let frames = SyntheticSequenceFactory.horizontalTracking(count: 6)
        let task = Task {
            try await engine.processSyntheticFrames(frames, samplingMode: .highPrecision) { _ in
                await engine.pause()
            }
        }
        try await Task.sleep(nanoseconds: 30_000_000)
        await engine.resume()
        let summary = try await task.value
        XCTAssertEqual(summary.capturedSampleCount, 6)
    }

    func testVideoImportReadsGeneratedClip() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vector-synth-\(UUID().uuidString).mp4")
        try await writeSyntheticMovie(to: url, frames: SyntheticSequenceFactory.horizontalTracking(count: 8, lagFrames: 0))
        defer { try? FileManager.default.removeItem(at: url) }

        let engine = VideoImportEngine()
        var count = 0
        let summary = try await engine.importVideo(at: url, samplingMode: .highPrecision) { _ in
            count += 1
        }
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
        XCTAssertTrue(writer.canAdd(input))
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        for frame in frames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            let time = CMTime(seconds: frame.timestamp, preferredTimescale: 600)
            XCTAssertTrue(adaptor.append(frame.buffer, withPresentationTime: time))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed {
            throw NSError(domain: "VECTORTests", code: 1, userInfo: [NSLocalizedDescriptionKey: writer.error?.localizedDescription ?? "writer failed"])
        }
    }
}
