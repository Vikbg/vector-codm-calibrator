import Foundation

struct AimStateSlice: Equatable, Sendable, Codable {
    var state: AimState
    var sampleCount: Int
    var framesWithTarget: Int
    var metrics: AimMetricsReport
    var meanOvershoot: Double
    var meanUndershoot: Double
    var acquisitionTime: Double
    var trackingStability: Double
}

struct ClipAimDiagnostics: Equatable, Sendable, Codable {
    var detectorProvenance: DetectorProvenance
    var detectorLabel: String
    var framesProcessed: Int
    var framesWithTarget: Int
    var hipfireFrames: Int
    var adsFrames: Int
    var sniperFrames: Int
    var unknownFrames: Int
    var overall: AimMetricsReport
    var slices: [AimStateSlice]
    var flickEvents: Int
    var meanConfidence: Double
    var notes: [String]

    var aimStateBreakdownText: String {
        "Hipfire \(hipfireFrames) · ADS \(adsFrames) · Lunette \(sniperFrames)"
    }
}

enum AimStateDiagnosticsBuilder {
    static func build(
        analyses: [FrameAnalysis],
        samples: [AimSample],
        provenance: DetectorProvenance,
        timestampRegularity: Double = 1
    ) -> ClipAimDiagnostics {
        let engine = AimMetricsEngine()
        let overall = engine.report(from: samples, timestampRegularity: timestampRegularity)
        let framesWithTarget = analyses.filter { !$0.target.lost }.count
        let confidences = analyses.compactMap { analysis -> Double? in
            analysis.target.lost ? nil : analysis.target.detection.confidence
        }
        let meanConfidence = confidences.isEmpty ? 0 : confidences.reduce(0, +) / Double(confidences.count)

        var slices: [AimStateSlice] = []
        for state in [AimState.hipfire, .ads, .sniperScope] {
            let indices = analyses.indices.filter { analyses[$0].aimState.state == state }
            let stateSamples = indices.compactMap { index -> AimSample? in
                guard index < samples.count else { return nil }
                return samples[index]
            }
            let metrics = engine.report(from: stateSamples, timestampRegularity: timestampRegularity)
            slices.append(
                AimStateSlice(
                    state: state,
                    sampleCount: stateSamples.count,
                    framesWithTarget: indices.filter { !analyses[$0].target.lost }.count,
                    metrics: metrics,
                    meanOvershoot: metrics.meanOvershoot.value,
                    meanUndershoot: meanUndershoot(samples: stateSamples),
                    acquisitionTime: metrics.acquisitionTime.value,
                    trackingStability: metrics.rotationRegularity.value
                )
            )
        }

        var notes = [
            "Détecteur actif : \(provenance.uiLabel).",
            "Les états Hipfire / ADS / Lunette sont classés automatiquement à partir de l’optique visible."
        ]
        if framesWithTarget == 0 {
            notes.append("Aucune cible n’a été observée. Les métriques de visée restent vides plutôt que d’être inventées.")
        }
        if provenance == .visionCV {
            notes.append("Aucun réseau Core ML n’a été exécuté. La détection vient du pipeline Vision CV (cibles et LEDs).")
        }

        return ClipAimDiagnostics(
            detectorProvenance: provenance,
            detectorLabel: provenance.uiLabel,
            framesProcessed: analyses.count,
            framesWithTarget: framesWithTarget,
            hipfireFrames: analyses.filter { $0.aimState.state == .hipfire }.count,
            adsFrames: analyses.filter { $0.aimState.state == .ads }.count,
            sniperFrames: analyses.filter { $0.aimState.state == .sniperScope }.count,
            unknownFrames: analyses.filter { $0.aimState.state == .unknown }.count,
            overall: overall,
            slices: slices,
            flickEvents: flickCount(samples: samples),
            meanConfidence: meanConfidence,
            notes: notes
        )
    }

    static func meanUndershoot(samples: [AimSample]) -> Double {
        let usable = samples.filter { !$0.trackingLost }
        guard usable.count >= 3 else { return 0 }
        var values: [Double] = []
        for sample in usable {
            let error = sample.target.x - sample.crosshair.x
            if abs(error) > 4, !sample.onTarget {
                values.append(abs(error))
            }
        }
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    static func flickCount(samples: [AimSample]) -> Int {
        let usable = samples.filter { !$0.trackingLost }
        guard usable.count >= 3 else { return 0 }
        var count = 0
        for index in 1..<usable.count {
            let dt = max(usable[index].timestamp - usable[index - 1].timestamp, 1e-4)
            let speed = usable[index].crosshair.distance(to: usable[index - 1].crosshair) / dt
            if speed > 180 {
                count += 1
            }
        }
        return count
    }
}
