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
                            Text("Caméra \(Int(session.profiles.activeProfile?.activeSensitivities.camera ?? 0))")
                                .font(.title2.monospacedDigit())
                            Text("L’optimiseur n’utilise pas de modèle de langage. Il ajuste un processus gaussien sur des essais bruités.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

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
                            Text("Aucune recommandation n’est émise tant que le protocole A/B/A n’a pas assez d’essais fiables.")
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
}
