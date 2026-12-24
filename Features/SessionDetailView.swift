import SwiftUI

struct SessionDetailView: View {
    @ObservedObject var session: SessionManager
    var record: SessionRecord

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VECTORCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(record.exercise.title)
                            .font(.title3.weight(.semibold))
                        Text(record.startedAt.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                        Text("RMSE \(record.metrics.rmse.formatted)")
                            .font(.title3.monospacedDigit())
                        if record.metrics.unit == .pixels {
                            Text("Unité : pixels. Aucune conversion en degrés sans calibration FOV.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                AimTrajectoryChart(
                    series: record.errorSeries,
                    calibration: record.metrics.unit == .degrees ? session.angularCalibration : nil
                )

                VECTORCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notes")
                            .font(.headline)
                        Text(record.notes.isEmpty ? "Aucune note." : record.notes)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
        }
        .background(VECTORTheme.background)
        .navigationTitle("Détail de session")
    }
}
