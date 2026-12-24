import CoreVideo
import Foundation
import Vision

struct TargetDetection: Equatable, Sendable {
    var boundingBox: PixelRect
    var center: PixelPoint
    var confidence: Double
    var trackingID: UUID
    var timestamp: TimeInterval
    var kind: DetectedTargetKind
    var provenance: DetectorProvenance

    init(
        boundingBox: PixelRect,
        center: PixelPoint,
        confidence: Double,
        trackingID: UUID,
        timestamp: TimeInterval,
        kind: DetectedTargetKind = .unknown,
        provenance: DetectorProvenance = .unavailable
    ) {
        self.boundingBox = boundingBox
        self.center = center
        self.confidence = confidence
        self.trackingID = trackingID
        self.timestamp = timestamp
        self.kind = kind
        self.provenance = provenance
    }
}

struct TargetTrackSample: Equatable, Sendable {
    var detection: TargetDetection
    var velocity: PixelVector
    var acceleration: PixelVector
    var directionChanged: Bool
    var lost: Bool
}

protocol TargetDetector: Sendable {
    var identifier: String { get }
    var isGameSpecificModel: Bool { get }
    /// When true, `EnemyDetectionEngine` uses this detector's boxes instead of Vision tracking.
    var usesAutomaticDetection: Bool { get }
    func detect(in frame: PixelFrame) async -> [TargetDetection]
}

extension TargetDetector {
    var usesAutomaticDetection: Bool { isGameSpecificModel }
}

/// Placeholder detector. No trained CODM Core ML weights are bundled.
struct UnavailableCoreMLDetector: TargetDetector {
    let identifier = "coreml-codm-untrained"
    let isGameSpecificModel = false
    let usesAutomaticDetection = false

    func detect(in frame: PixelFrame) async -> [TargetDetection] {
        []
    }
}

/// Deterministic color-blob detector used for synthetic sequences and optional manual color locks.
struct ColorBlobDetector: TargetDetector {
    let identifier = "color-blob"
    let isGameSpecificModel = false
    let usesAutomaticDetection = true
    var target: PixelBufferFactory.BGRA
    var tolerance: Int
    var trackingID: UUID

    init(
        target: PixelBufferFactory.BGRA = .targetMagenta,
        tolerance: Int = 48,
        trackingID: UUID = UUID()
    ) {
        self.target = target
        self.tolerance = tolerance
        self.trackingID = trackingID
    }

    func detect(in frame: PixelFrame) async -> [TargetDetection] {
        guard let box = Self.boundingBox(in: frame.buffer, target: target, tolerance: tolerance) else {
            return []
        }
        return [
            TargetDetection(
                boundingBox: box,
                center: box.center,
                confidence: 0.9,
                trackingID: trackingID,
                timestamp: frame.timestamp,
                kind: .colorBlob,
                provenance: .synthetic
            )
        ]
    }

    static func boundingBox(
        in buffer: CVPixelBuffer,
        target: PixelBufferFactory.BGRA,
        tolerance: Int
    ) -> PixelRect? {
        PixelBufferFactory.withReadableBGRA(buffer) { pixels, width, height, bytesPerRow in
            var minX = width
            var minY = height
            var maxX = -1
            var maxY = -1
            var count = 0

            for y in 0..<height {
                for x in 0..<width {
                    let offset = y * bytesPerRow + x * 4
                    let db = abs(Int(pixels[offset]) - Int(target.b))
                    let dg = abs(Int(pixels[offset + 1]) - Int(target.g))
                    let dr = abs(Int(pixels[offset + 2]) - Int(target.r))
                    if db <= tolerance, dg <= tolerance, dr <= tolerance {
                        minX = min(minX, x)
                        minY = min(minY, y)
                        maxX = max(maxX, x)
                        maxY = max(maxY, y)
                        count += 1
                    }
                }
            }

            guard count >= 8, maxX >= minX, maxY >= minY else { return nil }
            return PixelRect(
                x: Double(minX),
                y: Double(minY),
                width: Double(maxX - minX + 1),
                height: Double(maxY - minY + 1)
            )
        } ?? nil
    }
}

/// Manual selection followed by Vision object tracking. Tracking loss is explicit.
final class EnemyDetectionEngine: @unchecked Sendable {
    private(set) var trackingID = UUID()
    private(set) var lastObservation: VNDetectedObjectObservation?
    private(set) var lastSample: TargetTrackSample?
    private(set) var consecutiveLosses = 0
    private let lossThreshold: Int
    private let sequenceHandler = VNSequenceRequestHandler()
    var manualSelection: PixelRect?
    var detector: any TargetDetector = HybridCODMDetector()
    var preferredReticle: PixelPoint?

    init(lossThreshold: Int = 3) {
        self.lossThreshold = lossThreshold
    }

    func selectTarget(_ rect: PixelRect) {
        manualSelection = rect
        trackingID = UUID()
        lastObservation = nil
        lastSample = nil
        consecutiveLosses = 0
    }

    func reset() {
        manualSelection = nil
        lastObservation = nil
        lastSample = nil
        consecutiveLosses = 0
        trackingID = UUID()
    }

    func process(_ frame: PixelFrame) async -> TargetTrackSample {
        if detector.usesAutomaticDetection || detector.isGameSpecificModel || detector.identifier == "color-blob" {
            let detections = await detector.detect(in: frame)
            if let chosen = selectDetection(from: detections, frame: frame) {
                consecutiveLosses = 0
                return updateKinematics(detection: chosen, lost: false)
            }
            consecutiveLosses += 1
            return lostSample(at: frame.timestamp, fallback: lastSample?.detection)
        }

        if lastObservation == nil, let selection = manualSelection {
            let normalized = selection.visionNormalized(
                imageWidth: Double(frame.width),
                imageHeight: Double(frame.height)
            )
            lastObservation = VNDetectedObjectObservation(boundingBox: normalized)
            let detection = TargetDetection(
                boundingBox: selection,
                center: selection.center,
                confidence: 1,
                trackingID: trackingID,
                timestamp: frame.timestamp,
                kind: .manual,
                provenance: .manual
            )
            return updateKinematics(detection: detection, lost: false)
        }

        guard let previous = lastObservation else {
            consecutiveLosses += 1
            return lostSample(at: frame.timestamp, fallback: lastSample?.detection)
        }

        #if targetEnvironment(simulator)
        consecutiveLosses += 1
        return lostSample(at: frame.timestamp, fallback: lastSample?.detection)
        #else
        let request = VNTrackObjectRequest(detectedObjectObservation: previous)
        request.trackingLevel = .accurate

        do {
            try sequenceHandler.perform([request], on: frame.buffer)
            guard let result = request.results?.first as? VNDetectedObjectObservation,
                  result.confidence >= 0.3
            else {
                consecutiveLosses += 1
                return lostSample(at: frame.timestamp, fallback: lastSample?.detection)
            }

            lastObservation = result
            consecutiveLosses = 0
            let box = PixelRect.fromVisionNormalized(
                result.boundingBox,
                imageWidth: Double(frame.width),
                imageHeight: Double(frame.height)
            )
            let detection = TargetDetection(
                boundingBox: box,
                center: box.center,
                confidence: Double(result.confidence),
                trackingID: trackingID,
                timestamp: frame.timestamp,
                kind: .manual,
                provenance: .manual
            )
            return updateKinematics(detection: detection, lost: false)
        } catch {
            consecutiveLosses += 1
            return lostSample(at: frame.timestamp, fallback: lastSample?.detection)
        }
        #endif
    }

    private func selectDetection(from detections: [TargetDetection], frame: PixelFrame) -> TargetDetection? {
        guard !detections.isEmpty else { return nil }
        let reticle = preferredReticle ?? lastSample?.detection.center ?? PixelPoint(
            x: Double(frame.width) / 2,
            y: Double(frame.height) / 2
        )
        if let hybrid = detector as? HybridCODMDetector {
            return hybrid.nearest(to: reticle, in: detections)
        }
        return detections.min { lhs, rhs in
            lhs.center.distance(to: reticle) < rhs.center.distance(to: reticle)
        }
    }

    private func updateKinematics(detection: TargetDetection, lost: Bool) -> TargetTrackSample {
        let previous = lastSample
        let dt: Double
        if let previous {
            dt = max(detection.timestamp - previous.detection.timestamp, 1e-4)
        } else {
            dt = 1
        }

        let velocity: PixelVector
        if let previous, !previous.lost {
            velocity = PixelVector(
                dx: (detection.center.x - previous.detection.center.x) / dt,
                dy: (detection.center.y - previous.detection.center.y) / dt
            )
        } else {
            velocity = .zero
        }

        let acceleration: PixelVector
        if let previous, !previous.lost {
            acceleration = PixelVector(
                dx: (velocity.dx - previous.velocity.dx) / dt,
                dy: (velocity.dy - previous.velocity.dy) / dt
            )
        } else {
            acceleration = .zero
        }

        let directionChanged: Bool
        if let previous, previous.velocity.magnitude > 8, velocity.magnitude > 8 {
            let dot = previous.velocity.dx * velocity.dx + previous.velocity.dy * velocity.dy
            directionChanged = dot < 0
        } else {
            directionChanged = false
        }

        let sample = TargetTrackSample(
            detection: detection,
            velocity: velocity,
            acceleration: acceleration,
            directionChanged: directionChanged,
            lost: lost
        )
        lastSample = sample
        return sample
    }

    private func lostSample(at timestamp: TimeInterval, fallback: TargetDetection?) -> TargetTrackSample {
        let lost = consecutiveLosses >= lossThreshold
        if lost {
            lastObservation = nil
        }
        let detection = TargetDetection(
            boundingBox: fallback?.boundingBox ?? PixelRect(x: 0, y: 0, width: 1, height: 1),
            center: fallback?.center ?? .zero,
            confidence: 0,
            trackingID: trackingID,
            timestamp: timestamp
        )
        let sample = TargetTrackSample(
            detection: detection,
            velocity: lastSample?.velocity ?? .zero,
            acceleration: .zero,
            directionChanged: false,
            lost: true
        )
        lastSample = sample
        return sample
    }
}
