import Charts
import SwiftUI

struct AimTrajectoryChart: View {
    var series: AimErrorSeries?
    var calibration: AngularCalibration?

    var body: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Erreur de visée e(t) et e'(t)")
                    .font(.headline)
                if let series, !series.timestamps.isEmpty {
                    let points = ChartSeriesBuilder.aimPoints(series: series, calibration: calibration)
                    let unit = ChartSeriesBuilder.gatedUnit(series: series, calibration: calibration)
                    Text("Unité : \(unit.displayName)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if unit == .pixels {
                        Text("Aucune conversion en degrés sans calibration FOV.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Chart(points) { point in
                        LineMark(
                            x: .value("Temps", point.time),
                            y: .value("e(t)", point.error)
                        )
                        .foregroundStyle(VECTORTheme.accent)
                        LineMark(
                            x: .value("Temps", point.time),
                            y: .value("e'(t)", point.velocity)
                        )
                        .foregroundStyle(VECTORTheme.warning)
                    }
                    .chartYAxisLabel(unit.symbol)
                    .frame(height: 180)
                    HStack {
                        legendDot(VECTORTheme.accent, "e(t)")
                        legendDot(VECTORTheme.warning, "e'(t)")
                    }
                    .font(.caption)
                } else {
                    Text("La trajectoire apparaîtra dès que des images analysées seront disponibles.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func legendDot(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
        }
    }
}

struct SessionProgressChart: View {
    var sessions: [SessionRecord]

    var body: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Progression des sessions")
                    .font(.headline)
                let points = ChartSeriesBuilder.sessionProgress(sessions)
                if points.isEmpty {
                    Text("Aucune session enregistrée localement.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    if ChartSeriesBuilder.mixedUnits(in: points) {
                        Text("Certaines sessions sont en pixels et d’autres en degrés. VECTOR n’aligne pas ces unités.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Chart(points) { point in
                        LineMark(
                            x: .value("Date", point.date),
                            y: .value("RMSE", point.rmse)
                        )
                        PointMark(
                            x: .value("Date", point.date),
                            y: .value("RMSE", point.rmse)
                        )
                    }
                    .frame(height: 160)
                    Text("RMSE dans l’unité de chaque session. Les degrés n’apparaissent qu’avec une calibration FOV.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
