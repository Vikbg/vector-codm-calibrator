import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import UIKit

enum ClipPreviewError: Error, LocalizedError, Equatable {
    case noVideoTrack
    case generatorFailed(String)

    var errorDescription: String? {
        switch self {
        case .noVideoTrack:
            "Le clip ne contient aucune piste vidéo pour l’aperçu."
        case .generatorFailed(let message):
            "Impossible d’extraire une image d’aperçu : \(message)"
        }
    }
}

struct ClipPreviewFrame: @unchecked Sendable {
    var image: CGImage
    var pixelFrame: PixelFrame
    var timestamp: TimeInterval
}

/// Extracts a still frame so the player can seed target and crosshair calibration before analysis.
enum ClipPreviewExtractor {
    static func previewFrame(from url: URL, at seconds: TimeInterval = 0) async throws -> ClipPreviewFrame {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }

        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard !tracks.isEmpty else { throw ClipPreviewError.noVideoTrack }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)

        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        let cgImage: CGImage
        let actual: CMTime
        do {
            let result = try await generator.image(at: time)
            cgImage = result.image
            actual = result.actualTime
        } catch {
            throw ClipPreviewError.generatorFailed(error.localizedDescription)
        }

        guard let buffer = pixelBuffer(from: cgImage),
              let frame = PixelFrame(buffer: buffer, timestamp: actual.seconds, source: .importedVideo)
        else {
            throw ClipPreviewError.generatorFailed("conversion en PixelFrame impossible")
        }

        return ClipPreviewFrame(image: cgImage, pixelFrame: frame, timestamp: actual.seconds)
    }

    static func uiImage(from preview: ClipPreviewFrame) -> UIImage {
        UIImage(cgImage: preview.image)
    }

    private static func pixelBuffer(from image: CGImage) -> CVPixelBuffer? {
        let width = image.width
        let height = image.height
        guard let buffer = PixelBufferCopy.makeBGRA(width: width, height: height) else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        guard let context = CGContext(
            data: base,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}
