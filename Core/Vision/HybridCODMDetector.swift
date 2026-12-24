import Foundation

/// Fuses optional user-imported Core ML boxes with deterministic CODM CV detections.
/// When no `.mlpackage` is loaded, CV runs automatically and is labeled as such.
final class HybridCODMDetector: TargetDetector, @unchecked Sendable {
    let identifier: String
    let isGameSpecificModel = false
    let usesAutomaticDetection = true
    let provenance: DetectorProvenance
    let coreMLLoaded: Bool

    private let coreML: (any TargetDetector)?
    private let bullseyeDetector = TrainingRangeBullseyeDetector()
    private let ledDetector = CODMRedShoulderLEDDetector()
    private let trackingNamespace = UUID()
    private(set) var lastAimState = AimStateObservation(state: .unknown, confidence: 0, method: "none")
    private(set) var lastDetections: [TargetDetection] = []

    init(coreML: (any TargetDetector)? = nil) {
        let loaded = coreML?.usesAutomaticDetection == true && coreML?.identifier == "coreml-user-imported"
        self.coreML = loaded ? coreML : nil
        self.coreMLLoaded = loaded
        if loaded {
            self.identifier = "hybrid-coreml-cv"
            self.provenance = .hybrid
        } else {
            self.identifier = "vision-cv-targets-leds"
            self.provenance = .visionCV
        }
    }

    var uiLabel: String { provenance.uiLabel }

    func detect(in frame: PixelFrame) async -> [TargetDetection] {
        var detections: [TargetDetection] = []
        let scanned = PixelBufferFactory.withReadableBGRA(frame.buffer) { pixels, width, height, bytesPerRow -> ([BullseyeCandidate], [RedShoulderLEDCandidate], AimStateObservation) in
            let aim = AimStateClassifier().classify(
                pixels: pixels,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow
            )
            let bullseyes = bullseyeDetector.detect(
                pixels: pixels,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow
            )
            let leds = ledDetector.detect(
                pixels: pixels,
                width: width,
                height: height,
                bytesPerRow: bytesPerRow,
                bullseyes: bullseyes
            )
            return (bullseyes, leds, aim)
        }
        lastAimState = scanned?.2 ?? AimStateObservation(state: .unknown, confidence: 0, method: "unreadable-buffer")

        for bullseye in scanned?.0 ?? [] {
            detections.append(
                TargetDetection(
                    boundingBox: bullseye.boundingBox,
                    center: bullseye.center,
                    confidence: bullseye.confidence,
                    trackingID: trackingNamespace,
                    timestamp: frame.timestamp,
                    kind: .bullseye,
                    provenance: .visionCV
                )
            )
        }

        for led in scanned?.1 ?? [] {
            detections.append(
                TargetDetection(
                    boundingBox: led.enemyBox,
                    center: led.center,
                    confidence: led.confidence,
                    trackingID: trackingNamespace,
                    timestamp: frame.timestamp,
                    kind: .redShoulderLED,
                    provenance: .visionCV
                )
            )
        }

        if let coreML {
            let modelBoxes = await coreML.detect(in: frame)
            detections = fuse(cv: detections, coreML: modelBoxes, timestamp: frame.timestamp)
        }

        lastDetections = detections
        return detections
    }

    func nearest(to reticle: PixelPoint, in detections: [TargetDetection]) -> TargetDetection? {
        detections.min { lhs, rhs in
            let left = lhs.center.distance(to: reticle) - lhs.confidence * 8
            let right = rhs.center.distance(to: reticle) - rhs.confidence * 8
            return left < right
        }
    }

    private func fuse(
        cv: [TargetDetection],
        coreML: [TargetDetection],
        timestamp: TimeInterval
    ) -> [TargetDetection] {
        var fused = cv
        for model in coreML {
            if let index = fused.firstIndex(where: { iou($0.boundingBox, model.boundingBox) >= 0.18 || $0.center.distance(to: model.center) <= 28 }) {
                let current = fused[index]
                fused[index] = TargetDetection(
                    boundingBox: model.boundingBox,
                    center: model.center,
                    confidence: min(1, max(current.confidence, model.confidence) + 0.08),
                    trackingID: trackingNamespace,
                    timestamp: timestamp,
                    kind: .fused,
                    provenance: .hybrid
                )
            } else {
                fused.append(
                    TargetDetection(
                        boundingBox: model.boundingBox,
                        center: model.center,
                        confidence: model.confidence,
                        trackingID: trackingNamespace,
                        timestamp: timestamp,
                        kind: .enemyBody,
                        provenance: .coreML
                    )
                )
            }
        }
        return fused
    }

    private func iou(_ a: PixelRect, _ b: PixelRect) -> Double {
        let x1 = max(a.x, b.x)
        let y1 = max(a.y, b.y)
        let x2 = min(a.x + a.width, b.x + b.width)
        let y2 = min(a.y + a.height, b.y + b.height)
        let intersection = max(0, x2 - x1) * max(0, y2 - y1)
        let union = a.area + b.area - intersection
        guard union > 0 else { return 0 }
        return intersection / union
    }
}
