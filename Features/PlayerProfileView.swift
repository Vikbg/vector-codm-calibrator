import SwiftUI
import UIKit

struct PlayerProfileView: View {
    @ObservedObject var session: SessionManager
    @State private var exportMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let profile = session.profiles.activeProfile {
                        VECTORCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(profile.name).font(.title3.weight(.semibold))
                                Text("\(profile.playMode.title) · FOV \(Int(profile.fieldOfView))°")
                                    .foregroundStyle(.secondary)
                                ForEach(profile.activeSensitivities.labeledValues, id: \.key) { item in
                                    HStack {
                                        Text(item.label)
                                        Spacer()
                                        Text(String(format: "%.0f", item.value))
                                            .monospacedDigit()
                                        Button("Copier") {
                                            UIPasteboard.general.string = String(format: "%.0f", item.value)
                                        }
                                        .font(.caption)
                                    }
                                }
                            }
                        }
                    }

                    VECTORCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Confidentialité")
                                .font(.headline)
                            Text("Les vidéos ne sont pas conservées par défaut. L’historique local peut être entièrement supprimé.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button("Exporter le dernier rapport en CSV") {
                                exportCSV()
                            }
                            Button("Supprimer l’historique", role: .destructive) {
                                Task { await session.deleteHistory() }
                            }
                            if let exportMessage {
                                Text(exportMessage)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    DisclaimerBanner()
                }
                .padding(20)
            }
            .background(VECTORTheme.background)
            .navigationTitle("Profil joueur")
        }
    }

    private func exportCSV() {
        guard let report = session.latestReport else {
            exportMessage = "Aucun rapport à exporter."
            return
        }
        let csv = ReportGenerator().csv(for: [report])
        UIPasteboard.general.string = csv
        exportMessage = "CSV copié dans le presse-papiers."
    }
}
