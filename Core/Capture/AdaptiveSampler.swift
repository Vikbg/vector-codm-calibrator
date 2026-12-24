import Foundation

/// Downsamples incoming frames to a configurable analysis rate while preserving original timestamps.
struct AdaptiveSampler: Equatable, Sendable {
    var targetFramesPerSecond: Double
    private(set) var acceptedCount = 0
    private(set) var rejectedCount = 0
    private var lastAcceptedTimestamp: TimeInterval?

    init(targetFramesPerSecond: Double) {
        self.targetFramesPerSecond = min(max(targetFramesPerSecond, 1), 60)
    }

    var minimumInterval: TimeInterval {
        1.0 / targetFramesPerSecond
    }

    mutating func shouldAnalyze(timestamp: TimeInterval) -> Bool {
        guard timestamp.isFinite else {
            rejectedCount += 1
            return false
        }

        guard let last = lastAcceptedTimestamp else {
            lastAcceptedTimestamp = timestamp
            acceptedCount += 1
            return true
        }

        if timestamp + 1e-9 < last {
            rejectedCount += 1
            return false
        }

        if timestamp - last + 1e-9 >= minimumInterval {
            lastAcceptedTimestamp = timestamp
            acceptedCount += 1
            return true
        }

        rejectedCount += 1
        return false
    }

    mutating func reset() {
        acceptedCount = 0
        rejectedCount = 0
        lastAcceptedTimestamp = nil
    }
}

enum AnalysisPrecisionMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case economy
    case highPrecision

    var id: String { rawValue }

    var analysisFramesPerSecond: Double {
        switch self {
        case .economy: 15
        case .highPrecision: 30
        }
    }

    var title: String {
        switch self {
        case .economy: "Économique · 15 i/s analysées"
        case .highPrecision: "Haute précision · 30 i/s analysées"
        }
    }

    var opticalFlowStride: Int {
        switch self {
        case .economy: 8
        case .highPrecision: 4
        }
    }
}
