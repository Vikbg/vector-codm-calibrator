import Charts
import SwiftUI
import UIKit

struct OptimizerView: View {
    @ObservedObject var session: SessionManager

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VECTORCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Valeurs actuelles")
                                .font(.headline)
                            Text("Sensibilité de la caméra \(Int(session.profiles.activeProfile?.activeSensitivities.camera ?? 0))")
                            Text("Sensibilité de direction \(Int(session.profiles.activeProfile?.activeSensitivities.direction ?? 0))")
                                .font(.title2.monospacedDigit())
                            Text("L’optimiseur n’utilise pas de modèle de langage. Il ajuste un processus gaussien sur des essais bruités.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    gpCard
                    abaCard

                    AimDiagnosticsCard(
                        diagnostics: session.latestDiagnostics,
                        advice: session.latestAdvice,
                        progress: session.autoAnalysisProgress
                    )

                    if let recommendation = session.latestReport?.recommendation {
                        VECTORCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Recommandation")
                                    .font(.headline)
                                Text("\(recommendation.parameterLabel) : \(Int(recommendation.oldValue)) → \(Int(recommendation.proposedValue))")
                                    .font(.title3.weight(.semibold))
                                Text(recommendation.reason)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Text("Confiance \(Int(recommendation.confidence * 100)) %")
                                Button("Copier la valeur proposée") {
                                    UIPasteboard.general.string = String(Int(recommendation.proposedValue))
                                }
                                Text("Appliquez la valeur manuellement dans CODM, puis relancez l’exercice. VECTOR ne peut pas modifier le jeu.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        VECTORCard {
                            Text("Les observations du clip apparaissent ci-dessus. Une proposition chiffrée du processus gaussien reste retenue tant que le protocole A/B/A n’a pas assez d’essais fiables.")
                                .foregroundStyle(.secondary)
                        }
                    }

                    VECTORCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Convergence")
                                .font(.headline)
                            Chart(session.optimizerArchive.trials) { trial in
                                LineMark(
                                    x: .value("Essai", trial.date),
                                    y: .value("Coût", trial.cost)
                                )
                                PointMark(
                                    x: .value("Essai", trial.date),
                                    y: .value("Coût", trial.cost)
                                )
                            }
                            .frame(height: 180)
                            if session.optimizerArchive.trials.isEmpty {
                                Text("Pas encore d’historique d’essais.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(VECTORTheme.background)
            .navigationTitle("Optimizer")
        }
    }

    private var gpCard: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Coût prédit J(S)")
                    .font(.headline)
                let curve = ChartSeriesBuilder.gaussianProcessCurve(
                    process: session.currentOptimizer.process,
                    bounds: session.currentOptimizer.bounds
                )
                let trials = ChartSeriesBuilder.observedTrials(session.optimizerArchive.trials)
                if session.optimizerArchive.trials.isEmpty {
                    Text("La courbe et la bande d’incertitude apparaîtront après les premiers essais.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Chart {
                        ForEach(curve) { point in
                            AreaMark(
                                x: .value("Sensibilité", point.sensitivity),
                                yStart: .value("Bas", point.lower),
                                yEnd: .value("Haut", point.upper)
                            )
                            .foregroundStyle(VECTORTheme.accent.opacity(0.18))
                            LineMark(
                                x: .value("Sensibilité", point.sensitivity),
                                y: .value("J(S)", point.mean)
                            )
                            .foregroundStyle(VECTORTheme.accent)
                        }
                        ForEach(trials) { trial in
                            PointMark(
                                x: .value("Sensibilité", trial.sensitivity),
                                y: .value("Coût observé", trial.cost)
                            )
                            .foregroundStyle(VECTORTheme.warning)
                        }
                    }
                    .frame(height: 200)
                    Text("Bande : moyenne ± 1,96 σ du processus gaussien. Les points sont les essais observés.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var abaCard: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Comparaison A/B/A")
                    .font(.headline)
                let bars = ChartSeriesBuilder.abaComparison(session.optimizerArchive.trials)
                Chart(bars) { bar in
                    BarMark(
                        x: .value("Phase", bar.title),
                        y: .value("Coût moyen", bar.meanCost)
                    )
                    .foregroundStyle(bar.phase == .candidateB ? VECTORTheme.warning : VECTORTheme.accent)
                }
                .frame(height: 160)
                Text("A est la référence, B le candidat, puis A à nouveau. Une recommandation exige que B batte le bruit observé.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
