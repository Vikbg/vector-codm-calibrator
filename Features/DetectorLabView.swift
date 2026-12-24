import SwiftUI
import UniformTypeIdentifiers

struct DetectorLabView: View {
    @ObservedObject var session: SessionManager
    @State private var importerPresented = false

    var body: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Détecteurs et Core ML")
                    .font(.headline)
                Text(session.detectorStatus)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                StatusBadge(text: session.detectorProvenance.uiLabel, tone: VECTORTheme.accent)
                Text("VECTOR ne fournit aucun poids CODM entraîné. Sans modèle importé, le détecteur actif est Vision CV (Cibles & LEDs), pas un réseau Core ML. Un modèle importé reste sous votre responsabilité. Le dispatch Core ML est automatique (`computeUnits = .all`) : CPU, GPU et Neural Engine, sans épinglage manuel d’un cœur Neural Engine.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Importer un .mlpackage ou .mlmodelc") {
                    importerPresented = true
                }
                if session.importedModel != nil {
                    Button("Retirer le modèle importé", role: .destructive) {
                        Task { await session.removeImportedModel() }
                    }
                }
                Button(session.isBenchmarking ? "Benchmark en cours…" : "Lancer le benchmark local") {
                    Task { await session.runDetectorBenchmark() }
                }
                .disabled(session.isBenchmarking)

                if session.benchmarkResults.isEmpty {
                    Text("Le benchmark compare le détecteur de blobs synthétiques, le repli Core ML indisponible, et le modèle importé s’il existe. Il mesure latence, mémoire et état thermique, pas une exactitude de jeu.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(session.benchmarkResults) { result in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(result.detectorIdentifier)
                                .font(.subheadline.weight(.semibold))
                            Text(String(
                                format: "Médiane %.2f ms · p95 %.2f ms · Δ mémoire %.2f Mo",
                                result.medianLatencyMilliseconds,
                                result.p95LatencyMilliseconds,
                                Double(result.memoryDeltaBytes) / 1_048_576
                            ))
                            .font(.footnote.monospacedDigit())
                            Text("Thermique \(result.thermalStateBefore) → \(result.thermalStateAfter) · détections \(result.detectionCount)/\(result.frameCount)")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $importerPresented,
            allowedContentTypes: CoreMLModelStore.importableTypes
        ) { result in
            if case let .success(url) = result {
                Task { await session.importCoreMLModel(from: url) }
            }
        }
    }
}
