import SwiftUI
import UIKit

struct PlayerProfileView: View {
    @ObservedObject var session: SessionManager
    @State private var exportMessage: String?
    @State private var retainImportedVideo = false
    @State private var retainAnalysisFrames = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VECTORCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Profil MJ par défaut (Viktor)")
                                .font(.headline)
                            Text("Préremplit le baseline MODE MJ : Accélération vitesse 246, résolution NON, gyroscope 0.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button("Appliquer le profil MJ par défaut (Viktor)") {
                                Task { await session.applyViktorPreset() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }

                    if let profile = session.profiles.activeProfile {
                        VECTORCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(profile.name).font(.title3.weight(.semibold))
                                Text("\(profile.playMode.title) · FOV \(Int(profile.fieldOfView))°")
                                    .foregroundStyle(.secondary)
                                Text("Mode rotation : \(profile.accelerationMode.title)")
                                if profile.accelerationMode == .speedAcceleration {
                                    Text("Valeur d’accélération : \(Int(profile.accelerationValue.rounded()))")
                                }
                                Text("Associer la sensibilité à la résolution : \(profile.associateSensitivityWithResolution ? "OUI" : "NON")")
                                Text("Changement de sensibilité : \(profile.sensitivityChangeTiming.title)")
                                    .font(.footnote)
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
                            Text("Checklist CODM")
                                .font(.headline)
                            Text("Copiez la liste, puis saisissez chaque valeur à la main dans CODM. VECTOR ne modifie jamais les réglages du jeu.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button("Copier la checklist complète") {
                                UIPasteboard.general.string = session.sensitivityChecklistText()
                                exportMessage = "Checklist copiée. Les modifications restent manuelles."
                            }
                        }
                    }

                    SessionProgressChart(sessions: session.sessions)

                    VECTORCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Confidentialité")
                                .font(.headline)
                            Text("Aucune analytique, aucun envoi réseau. Les vidéos ne sont pas conservées par défaut. L’historique local peut être exporté ou entièrement effacé.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Toggle("Conserver la vidéo importée", isOn: $retainImportedVideo)
                            Toggle("Conserver les images d’analyse", isOn: $retainAnalysisFrames)
                            Text("Analytique : désactivée en permanence.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button("Exporter l’état local en JSON") {
                                Task { await exportJSON() }
                            }
                            Button("Exporter le dernier rapport en CSV") {
                                exportCSV()
                            }
                            Button("Supprimer l’historique", role: .destructive) {
                                Task { await session.deleteHistory() }
                            }
                            Button("Effacer toutes les données locales", role: .destructive) {
                                Task { await session.wipeAllLocalData() }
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
            .onAppear {
                retainImportedVideo = session.privacy.retainImportedVideo
                retainAnalysisFrames = session.privacy.retainAnalysisFrames
            }
            .onChange(of: retainImportedVideo) { _, _ in
                persistPrivacy()
            }
            .onChange(of: retainAnalysisFrames) { _, _ in
                persistPrivacy()
            }
        }
    }

    private func persistPrivacy() {
        Task {
            await session.updatePrivacy(
                retainImportedVideo: retainImportedVideo,
                retainAnalysisFrames: retainAnalysisFrames
            )
        }
    }

    private func exportJSON() async {
        guard let json = await session.exportLocalJSON() else {
            exportMessage = "Export JSON impossible."
            return
        }
        UIPasteboard.general.string = json
        exportMessage = "JSON local copié dans le presse-papiers."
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
