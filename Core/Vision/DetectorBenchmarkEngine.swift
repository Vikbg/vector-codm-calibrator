import Foundation

struct DetectorBenchmarkResult: Equatable, Sendable, Identifiable {
    var id: String { detectorIdentifier }
    var detectorIdentifier: String
    var frameCount: Int
    var detectionCount: Int
    var medianLatencyMilliseconds: Double
    var p95LatencyMilliseconds: Double
    var memoryDeltaBytes: Int64
    var thermalStateBefore: String
    var thermalStateAfter: String
    var notes: [String]
}

enum LatencyStatistics {
    static func median(_ values: [Double]) -> Double {
        percentile(values, 0.50)
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        if sorted.count == 1 { return sorted[0] }
        let clamped = min(max(p, 0), 1)
        let rank = clamped * Double(sorted.count - 1)
        let lower = Int(rank.rounded(.down))
        let upper = Int(rank.rounded(.up))
        if lower == upper { return sorted[lower] }
        let weight = rank - Double(lower)
        return sorted[lower] * (1 - weight) + sorted[upper] * weight
    }
}

/// Measures real inference latency, memory delta, and thermal state. Does not invent accuracy.
struct DetectorBenchmarkEngine: Sendable {
    func benchmark(
        detector: any TargetDetector,
        frames: [PixelFrame]
    ) async -> DetectorBenchmarkResult {
        let thermalBefore = SystemTelemetry.current(
            capturedFramesPerSecond: 0,
            analyzedFramesPerSecond: 0,
            capturedSampleCount: 0,
            analyzedSampleCount: 0,
            droppedForSamplingCount: 0
        )
        let memoryBefore = Int64(SystemTelemetry.currentMemoryFootprintBytes())

        var latencies: [Double] = []
        var detections = 0
        latencies.reserveCapacity(frames.count)

        for frame in frames {
            let started = DispatchTime.now().uptimeNanoseconds
            let found = await detector.detect(in: frame)
            let elapsed = DispatchTime.now().uptimeNanoseconds - started
            latencies.append(Double(elapsed) / 1_000_000)
            detections += found.count
        }

        let memoryAfter = Int64(SystemTelemetry.currentMemoryFootprintBytes())
        let thermalAfter = SystemTelemetry.current(
            capturedFramesPerSecond: 0,
            analyzedFramesPerSecond: 0,
            capturedSampleCount: 0,
            analyzedSampleCount: 0,
            droppedForSamplingCount: 0
        )

        var notes = [
            "Latence mesurée localement sur \(frames.count) images. Aucun pourcentage d’exactitude n’est publié.",
            "Unités de calcul Core ML : automatiques (CPU / GPU / Neural Engine). VECTOR ne fixe pas un cœur Neural Engine."
        ]
        if detector.identifier == UnavailableCoreMLDetector().identifier || detector.identifier == "coreml-unavailable" {
            notes.append("Aucun modèle Core ML utilisateur n’est chargé : le détecteur de repli renvoie zéro cible.")
        }
        if detector.identifier == "coreml-user-imported" {
            notes.append("Le modèle importé n’est pas un modèle CODM fourni par VECTOR. Sa précision n’a pas été mesurée ici.")
        }

        return DetectorBenchmarkResult(
            detectorIdentifier: detector.identifier,
            frameCount: frames.count,
            detectionCount: detections,
            medianLatencyMilliseconds: LatencyStatistics.median(latencies),
            p95LatencyMilliseconds: LatencyStatistics.percentile(latencies, 0.95),
            memoryDeltaBytes: memoryAfter - memoryBefore,
            thermalStateBefore: thermalBefore.thermalStateTitle,
            thermalStateAfter: thermalAfter.thermalStateTitle,
            notes: notes
        )
    }

    func compare(
        detectors: [any TargetDetector],
        frames: [PixelFrame]
    ) async -> [DetectorBenchmarkResult] {
        var results: [DetectorBenchmarkResult] = []
        for detector in detectors {
            results.append(await benchmark(detector: detector, frames: frames))
        }
        return results
    }
}

enum SyntheticBenchmarkFrames {
    static func sequence(count: Int = 12) -> [PixelFrame] {
        (0..<count).compactMap { index in
            let buffer = PixelBufferFactory.solid(width: 160, height: 90, color: .darkGray)
            guard let buffer else { return nil }
            let x = 30 + Double(index) * 4
            PixelBufferFactory.fillRect(
                buffer,
                rect: PixelRect(x: x - 6, y: 39, width: 12, height: 12),
                color: .targetMagenta
            )
            PixelBufferFactory.drawCrosshair(buffer, center: PixelPoint(x: x - 3, y: 45))
            return PixelFrame(buffer: buffer, timestamp: Double(index) / 30, source: .synthetic)
        }
    }
}
