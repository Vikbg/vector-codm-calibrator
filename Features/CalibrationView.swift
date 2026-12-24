import SwiftUI

struct CalibrationView: View {
    @ObservedObject var session: SessionManager
    @State private var offsetX = 0.0
    @State private var offsetY = 0.0
    @State private var fov = 70.0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VECTORCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Exercices")
                                .font(.headline)
                            ForEach(ExerciseKind.allCases) { exercise in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(exercise.title).font(.subheadline.weight(.semibold))
                                    Text(exercise.summary)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    VECTORCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Réticule")
                                .font(.headline)
                            Text("Le centre de l’image n’est jamais pris comme vérité. Un offset manuel reste disponible si la détection automatique est incertaine.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Stepper("Offset X \(Int(offsetX)) px", value: $offsetX, in: -80...80)
                            Stepper("Offset Y \(Int(offsetY)) px", value: $offsetY, in: -80...80)
                            Button("Appliquer la calibration du réticule") {
                                session.crosshairCalibration.offsetX = offsetX
                                session.crosshairCalibration.offsetY = offsetY
                            }
                        }
                    }

                    DetectorLabView(session: session)

                    VECTORCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("FOV")
                                .font(.headline)
                            Text("Sans FOV et résolution, VECTOR affiche des pixels et refuse de les présenter comme des degrés.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Stepper("FOV horizontal \(Int(fov))°", value: $fov, in: 40...120)
                            Button("Enregistrer le FOV du profil") {
                                Task { await saveFOV() }
                            }
                            StatusBadge(text: "Calibration angulaire à confirmer sur iPhone", tone: VECTORTheme.warning)
                        }
                    }
                }
                .padding(20)
            }
            .background(VECTORTheme.background)
            .navigationTitle("Calibration")
            .onAppear {
                offsetX = session.crosshairCalibration.offsetX
                offsetY = session.crosshairCalibration.offsetY
                fov = session.profiles.activeProfile?.fieldOfView ?? 70
            }
        }
    }

    private func saveFOV() async {
        guard var profile = session.profiles.activeProfile else { return }
        profile.fieldOfView = fov
        await session.profiles.upsert(profile)
    }
}
