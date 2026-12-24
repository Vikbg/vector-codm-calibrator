import SwiftUI

struct AutoClipAnalysisView: View {
    @ObservedObject var session: SessionManager

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("VECTOR peut analyser le clip automatiquement : cibles, LEDs d’épaule, Hipfire / ADS / Lunette. Aucun tap n’est requis.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                StatusBadge(text: session.detectorProvenance.uiLabel, tone: VECTORTheme.accent)

                if let clip = session.pendingClip {
                    Image(uiImage: clip.previewImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 280)
                        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                if session.autoAnalysisProgress.isRunning {
                    progressBlock
                }

                Button("Analyser automatiquement") {
                    Task { await session.analyzePendingClipAutomatically() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(session.pendingClip == nil || session.isAnalyzing)

                Button("Revue manuelle (optionnelle)") {
                    session.openManualClipReview()
                }
                .buttonStyle(.bordered)

                Button("Annuler") {
                    session.cancelClipCalibration()
                }
                .buttonStyle(.bordered)

                Spacer()
            }
            .padding(20)
            .background(VECTORTheme.background)
            .navigationTitle("Analyse automatique")
            .sheet(isPresented: $session.showManualClipReview) {
                ClipCalibrationView(session: session)
            }
        }
    }

    private var progressBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: session.autoAnalysisProgress.fractionComplete)
            Text("Images traitées : \(session.autoAnalysisProgress.framesProcessed)")
                .font(.footnote.monospacedDigit())
            Text("Cibles trouvées : \(session.autoAnalysisProgress.targetsFound)")
                .font(.footnote.monospacedDigit())
            Text("Hipfire \(session.autoAnalysisProgress.hipfireFrames) · ADS \(session.autoAnalysisProgress.adsFrames) · Lunette \(session.autoAnalysisProgress.sniperFrames)")
                .font(.footnote.monospacedDigit())
            StatusBadge(text: session.autoAnalysisProgress.detectorLabel, tone: VECTORTheme.good)
        }
    }
}

struct AimDiagnosticsCard: View {
    var diagnostics: ClipAimDiagnostics?
    var advice: [ClipSensitivityAdvice]
    var progress: AutoAnalysisProgress

    var body: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Diagnostic de visée")
                    .font(.headline)
                if progress.isRunning {
                    ProgressView(value: progress.fractionComplete)
                    Text("Images \(progress.framesProcessed) · cibles \(progress.targetsFound)")
                        .font(.footnote.monospacedDigit())
                    Text("Hipfire \(progress.hipfireFrames) · ADS \(progress.adsFrames) · Lunette \(progress.sniperFrames)")
                        .font(.footnote)
                    StatusBadge(text: progress.detectorLabel, tone: VECTORTheme.accent)
                } else if let diagnostics {
                    StatusBadge(text: diagnostics.detectorLabel, tone: VECTORTheme.accent)
                    Text("Images \(diagnostics.framesProcessed) · cibles observées \(diagnostics.framesWithTarget)")
                        .font(.footnote.monospacedDigit())
                    Text(diagnostics.aimStateBreakdownText)
                        .font(.footnote)
                    Text(String(format: "Confiance moyenne %.0f %% · flicks %d", diagnostics.meanConfidence * 100, diagnostics.flickEvents))
                        .font(.footnote.monospacedDigit())
                    ForEach(diagnostics.slices, id: \.state) { slice in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(slice.state.title).font(.subheadline.weight(.semibold))
                            Text(String(
                                format: "Dépassement %.1f · sous-visée %.1f · acquisition %.2f s · stabilité %.0f %%",
                                slice.meanOvershoot,
                                slice.meanUndershoot,
                                slice.acquisitionTime,
                                slice.trackingStability * 100
                            ))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                    }
                    ForEach(advice) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.subheadline.weight(.semibold))
                            Text(item.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text("Importez un clip puis lancez « Analyser automatiquement ». Les métriques apparaissent ici sans sélection manuelle.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
