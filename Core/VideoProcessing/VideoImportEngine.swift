import AVFoundation
import CoreMedia
import CoreVideo
import Foundation

enum VideoImportError: Error, LocalizedError, Equatable {
    case noVideoTrack
    case readerFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .noVideoTrack:
            "Le fichier ne contient aucune piste vidéo exploitable."
        case .readerFailed(let message):
            "Lecture vidéo impossible : \(message)"
        case .cancelled:
            "Import vidéo annulé."
        }
    }
}

/// Decodes a recorded clip into `PixelFrame` values and feeds the same pipeline as live capture.
actor VideoImportEngine {
    private var cancelled = false
    private var paused = false

    func cancel() {
        cancelled = true
    }

    func pause() {
        paused = true
    }

    func resume() {
        paused = false
    }

    func resetControlFlags() {
        cancelled = false
        paused = false
    }

    func isPaused() -> Bool {
        paused
    }

    func importVideo(
        at url: URL,
        samplingMode: AnalysisPrecisionMode,
        source: FrameSourceKind = .importedVideo,
        onFrame: @escaping @Sendable (PixelFrame) async -> Void
    ) async throws -> VideoImportSummary {
        resetControlFlags()

        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else { throw VideoImportError.noVideoTrack }

        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        let provider = reader.outputProvider(for: output)
        do {
            try reader.start()
        } catch {
            throw VideoImportError.readerFailed(error.localizedDescription)
        }

        var sampler = AdaptiveSampler(targetFramesPerSecond: samplingMode.analysisFramesPerSecond)
        var captured = CaptureQuality()
        var analyzed = CaptureQuality()
        var firstTimestamp: TimeInterval?
        var lastTimestamp: TimeInterval = 0

        while true {
            if cancelled {
                reader.cancelReading()
                throw VideoImportError.cancelled
            }

            while paused {
                try await Task.sleep(nanoseconds: 50_000_000)
                if cancelled {
                    reader.cancelReading()
                    throw VideoImportError.cancelled
                }
            }

            let sample: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>?
            do {
                sample = try await nextSample(from: provider, timeoutSeconds: 8)
            } catch {
                reader.cancelReading()
                throw VideoImportError.readerFailed(error.localizedDescription)
            }
            guard let sample else { break }

            let timestamp = sample.presentationTimeStamp.seconds
            guard timestamp.isFinite else { continue }

            captured.recordSample(at: timestamp)
            if firstTimestamp == nil { firstTimestamp = timestamp }
            lastTimestamp = timestamp

            guard sampler.shouldAnalyze(timestamp: timestamp) else { continue }
            // Copy inside the unsafe sample callback so a non-Sendable CVPixelBuffer is never returned across isolation.
            let frame = sample.withUnsafeSampleBuffer { buffer -> PixelFrame? in
                guard let imageBuffer = CMSampleBufferGetImageBuffer(buffer),
                      let copied = PixelBufferCopy.copy(imageBuffer)
                else { return nil }
                return PixelFrame(buffer: copied, timestamp: timestamp, source: source)
            }
            guard let frame else { continue }

            analyzed.recordSample(at: timestamp)
            await onFrame(frame)
        }

        if reader.status == .failed {
            throw VideoImportError.readerFailed(reader.error?.localizedDescription ?? "échec de lecture")
        }

        let duration = max(0, lastTimestamp - (firstTimestamp ?? lastTimestamp))
        return VideoImportSummary(
            capturedSampleCount: captured.sampleCount,
            analyzedSampleCount: analyzed.sampleCount,
            duration: duration,
            capturedFramesPerSecond: captured.estimatedFramesPerSecond,
            analyzedFramesPerSecond: analyzed.estimatedFramesPerSecond
        )
    }

    private func nextSample(
        from provider: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>,
        timeoutSeconds: TimeInterval
    ) async throws -> CMReadySampleBuffer<CMSampleBuffer.DynamicContent>? {
        try await withThrowingTaskGroup(of: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>?.self) { group in
            group.addTask {
                try await provider.next()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                throw VideoImportError.readerFailed("Lecture d’une image vidéo trop longue.")
            }
            let sample = try await group.next()!
            group.cancelAll()
            return sample
        }
    }

    func processSyntheticFrames(
        _ frames: [PixelFrame],
        samplingMode: AnalysisPrecisionMode,
        onFrame: @escaping @Sendable (PixelFrame) async -> Void
    ) async throws -> VideoImportSummary {
        resetControlFlags()
        var sampler = AdaptiveSampler(targetFramesPerSecond: samplingMode.analysisFramesPerSecond)
        var captured = CaptureQuality()
        var analyzed = CaptureQuality()

        for frame in frames {
            if cancelled { throw VideoImportError.cancelled }
            while paused {
                try await Task.sleep(nanoseconds: 10_000_000)
                if cancelled { throw VideoImportError.cancelled }
            }
            captured.recordSample(at: frame.timestamp)
            guard sampler.shouldAnalyze(timestamp: frame.timestamp) else { continue }
            analyzed.recordSample(at: frame.timestamp)
            await onFrame(frame)
        }

        let duration: TimeInterval
        if let first = frames.first?.timestamp, let last = frames.last?.timestamp {
            duration = max(0, last - first)
        } else {
            duration = 0
        }

        return VideoImportSummary(
            capturedSampleCount: captured.sampleCount,
            analyzedSampleCount: analyzed.sampleCount,
            duration: duration,
            capturedFramesPerSecond: captured.estimatedFramesPerSecond,
            analyzedFramesPerSecond: analyzed.estimatedFramesPerSecond
        )
    }
}

struct VideoImportSummary: Equatable, Sendable {
    var capturedSampleCount: Int
    var analyzedSampleCount: Int
    var duration: TimeInterval
    var capturedFramesPerSecond: Double
    var analyzedFramesPerSecond: Double
}
