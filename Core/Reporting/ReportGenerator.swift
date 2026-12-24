import Foundation

struct SessionReport: Equatable, Identifiable, Sendable, Codable {
    var id: UUID
    var date: Date
    var duration: TimeInterval
    var exercise: ExerciseKind
    var sensitivities: SensitivitySet
    var metrics: AimMetricsReport
    var result: ExerciseResult
    var recommendation: SensitivityRecommendation?
    var source: FrameSourceKind
    var reliability: ReliabilityIndicator
}

struct ReportGenerator: Sendable {
    func makeReport(
        session: SessionRecord,
        result: ExerciseResult,
        recommendation: SensitivityRecommendation?
    ) -> SessionReport {
        SessionReport(
            id: session.id,
            date: session.startedAt,
            duration: session.endedAt.timeIntervalSince(session.startedAt),
            exercise: session.exercise,
            sensitivities: session.sensitivitySnapshot,
            metrics: session.metrics,
            result: result,
            recommendation: recommendation,
            source: session.source,
            reliability: session.metrics.reliability
        )
    }

    func jsonData(for report: SessionReport) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(report)
    }

    func csv(for reports: [SessionReport]) -> String {
        var rows = [
            "id,date,exercise,duration_s,unit,rmse,mae,max_error,variance,std,settling_s,overshoot,lag_s,time_on_target,acquisition_s,regularity,reliability,source"
        ]
        let formatter = ISO8601DateFormatter()
        for report in reports {
            let metrics = report.metrics
            let columns: [String] = [
                report.id.uuidString,
                formatter.string(from: report.date),
                report.exercise.rawValue,
                String(format: "%.3f", report.duration),
                metrics.unit.rawValue,
                String(format: "%.5f", metrics.rmse.value),
                String(format: "%.5f", metrics.mae.value),
                String(format: "%.5f", metrics.maxError.value),
                String(format: "%.5f", metrics.variance.value),
                String(format: "%.5f", metrics.standardDeviation.value),
                String(format: "%.5f", metrics.settlingTime.value),
                String(format: "%.5f", metrics.meanOvershoot.value),
                String(format: "%.5f", metrics.trackingLag.value),
                String(format: "%.5f", metrics.timeOnTargetRate.value),
                String(format: "%.5f", metrics.acquisitionTime.value),
                String(format: "%.5f", metrics.rotationRegularity.value),
                report.reliability.level.rawValue,
                report.source.rawValue
            ]
            rows.append(columns.joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }
}
