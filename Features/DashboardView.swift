import Charts
import SwiftUI

struct DashboardView: View {
    @ObservedObject var session: SessionManager

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    profileCard
                    lastSessionCard
                    DisclaimerBanner()
                }
                .padding(20)
            }
            .background(VECTORTheme.background)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("VECTOR")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .tracking(3)
                .foregroundStyle(VECTORTheme.accent)
            Text("Laboratoire de sensibilité")
                .font(.system(size: 30, weight: .semibold, design: .rounded))
            Text("Mesure expérimentale, locale et passive.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 12)
    }

    private var profileCard: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Profil actif")
                    .font(.headline)
                Text(session.profiles.activeProfile?.name ?? "Aucun profil")
                    .font(.title3.weight(.semibold))
                HStack {
                    metric("Caméra", value: session.profiles.activeProfile?.activeSensitivities.camera ?? 0)
                    metric("ADS", value: session.profiles.activeProfile?.activeSensitivities.ads ?? 0)
                    metric("FOV", value: session.profiles.activeProfile?.fieldOfView ?? 0)
                }
            }
        }
    }

    private var lastSessionCard: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Dernière session")
                    .font(.headline)
                if let result = session.latestResult {
                    Text(result.exercise.title)
                    Text("RMSE \(result.metrics.rmse.formatted)")
                        .font(.title3.monospacedDigit())
                    StatusBadge(
                        text: "Fiabilité \(result.metrics.reliability.level.title)",
                        tone: result.metrics.reliability.level == .high ? VECTORTheme.good : VECTORTheme.warning
                    )
                    if result.metrics.unit == .pixels {
                        Text("Unité : pixels. Aucune conversion en degrés sans calibration FOV.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Chart {
                        BarMark(
                            x: .value("Métrique", "RMSE"),
                            y: .value("Valeur", result.metrics.rmse.value)
                        )
                        BarMark(
                            x: .value("Métrique", "MAE"),
                            y: .value("Valeur", result.metrics.mae.value)
                        )
                    }
                    .frame(height: 140)
                } else {
                    Text("Aucune session analysée pour le moment.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func metric(_ label: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(String(format: "%.0f", value))
                .font(.title3.monospacedDigit().weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
