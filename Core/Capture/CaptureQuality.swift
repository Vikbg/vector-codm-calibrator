import Foundation

struct CaptureQuality: Equatable, Sendable {
    private static let maximumRetainedTimestamps = 120

    private(set) var sampleCount = 0
    private(set) var estimatedFramesPerSecond = 0.0
    private var recentTimestamps: [TimeInterval] = []

    mutating func recordSample(at timestamp: TimeInterval) {
        guard timestamp.isFinite else { return }
        if let latest = recentTimestamps.last, timestamp <= latest {
            return
        }

        sampleCount += 1
        recentTimestamps.append(timestamp)
        let cutoff = timestamp - 1
        recentTimestamps.removeAll { $0 < cutoff }
        if recentTimestamps.count > Self.maximumRetainedTimestamps {
            recentTimestamps.removeFirst(recentTimestamps.count - Self.maximumRetainedTimestamps)
        }

        guard let first = recentTimestamps.first,
              timestamp > first,
              recentTimestamps.count > 1
        else {
            estimatedFramesPerSecond = 0
            return
        }

        estimatedFramesPerSecond = Double(recentTimestamps.count - 1) / (timestamp - first)
    }

    mutating func reset() {
        sampleCount = 0
        estimatedFramesPerSecond = 0
        recentTimestamps.removeAll(keepingCapacity: true)
    }

    var timestampRegularity: Double {
        guard recentTimestamps.count >= 3 else { return recentTimestamps.count >= 2 ? 0.5 : 0 }
        var intervals: [Double] = []
        intervals.reserveCapacity(recentTimestamps.count - 1)
        for index in 1..<recentTimestamps.count {
            intervals.append(recentTimestamps[index] - recentTimestamps[index - 1])
        }
        let mean = intervals.reduce(0, +) / Double(intervals.count)
        guard mean > 0 else { return 0 }
        let variance = intervals.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(intervals.count)
        let coefficient = sqrt(variance) / mean
        return max(0, min(1, 1 - coefficient))
    }
}

enum CaptureSamplingMode: String, CaseIterable, Hashable, Identifiable, Sendable {
    case economy
    case precision

    var id: String { rawValue }

    var framesPerSecond: Int32 {
        switch self {
        case .economy: 15
        case .precision: 30
        }
    }

    var analysisMode: AnalysisPrecisionMode {
        switch self {
        case .economy: .economy
        case .precision: .highPrecision
        }
    }

    var title: String {
        switch self {
        case .economy: "Économique · 15 i/s"
        case .precision: "Précision · 30 i/s"
        }
    }
}
