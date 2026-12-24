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
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw VideoImportError.readerFailed("Impossible d’ajouter la sortie vidéo.")
        }
        reader.add(output)
        guard reader.startReading() else {
            throw VideoImportError.readerFailed(reader.error?.localizedDescription ?? "démarrage refusé")
        }

        var sampler = AdaptiveSampler(targetFramesPerSecond: samplingMode.analysisFramesPerSecond)
        var captured = CaptureQuality()
        var analyzed = CaptureQuality()
        var firstTimestamp: TimeInterval?
        var lastTimestamp: TimeInterval = 0

        while reader.status == .reading {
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

            guard let sampleBuffer = output.copyNextSampleBuffer() else { break }
            guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { continue }
            let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
            guard timestamp.isFinite else { continue }

            captured.recordSample(at: timestamp)
            if firstTimestamp == nil { firstTimestamp = timestamp }
            lastTimestamp = timestamp

            guard sampler.shouldAnalyze(timestamp: timestamp) else { continue }
            guard let copied = PixelBufferCopy.copy(imageBuffer),
                  let frame = PixelFrame(buffer: copied, timestamp: timestamp, source: source)
            else { continue }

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
