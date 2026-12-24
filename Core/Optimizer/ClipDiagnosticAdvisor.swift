import Foundation

struct ClipSensitivityAdvice: Equatable, Sendable, Codable, Identifiable {
    var id: String { parameterKey + "-" + aimState.rawValue }
    var aimState: AimState
    var parameterKey: String
    var parameterLabel: String
    var currentValue: Double
    var suggestedDelta: Int
    var title: String
    var detail: String
    var confidence: Double
}

/// First-clip French observations. These are not A/B/A-validated sensitivity changes.
enum ClipDiagnosticAdvisor {
    static func advise(
        diagnostics: ClipAimDiagnostics,
        profile: CODMProfile
    ) -> [ClipSensitivityAdvice] {
        var advice: [ClipSensitivityAdvice] = []
        let sensitivities = profile.activeSensitivities

        if diagnostics.framesWithTarget == 0 {
            advice.append(
                ClipSensitivityAdvice(
                    aimState: .unknown,
                    parameterKey: "none",
                    parameterLabel: "Aucune cible",
                    currentValue: 0,
                    suggestedDelta: 0,
                    title: "Aucune cible détectée",
                    detail: "VECTOR n’émet pas de correction de sensibilité tant qu’aucune cible ou LED n’a été observée dans le clip.",
                    confidence: 0.2
                )
            )
            return advice
        }

        for slice in diagnostics.slices where slice.framesWithTarget >= 4 {
            let current = sensitivities.value(for: slice.state.sensitivityParameterKey) ?? sensitivities.camera
            let overshoot = slice.meanOvershoot
            let undershoot = slice.meanUndershoot
            let acquisition = slice.acquisitionTime
            let stability = slice.trackingStability

            if overshoot > 10, overshoot >= undershoot {
                advice.append(
                    ClipSensitivityAdvice(
                        aimState: slice.state,
                        parameterKey: slice.state.sensitivityParameterKey,
                        parameterLabel: slice.state.sensitivityParameterLabel,
                        currentValue: current,
                        suggestedDelta: -8,
                        title: "\(slice.state.title) : dépassements observés",
                        detail: "Les dépassements moyens (\(format(overshoot))) sont compatibles avec une \(slice.state.sensitivityParameterLabel.lowercased()) trop haute. Essayez \(Int(current.rounded()) - 8) dans CODM, puis rejouez le même exercice. Ceci est une observation de clip, pas une validation A/B/A.",
                        confidence: min(0.72, 0.35 + overshoot / 80)
                    )
                )
            } else if undershoot > 14, acquisition > 0.28 || stability < 0.45 {
                advice.append(
                    ClipSensitivityAdvice(
                        aimState: slice.state,
                        parameterKey: slice.state.sensitivityParameterKey,
                        parameterLabel: slice.state.sensitivityParameterLabel,
                        currentValue: current,
                        suggestedDelta: 8,
                        title: "\(slice.state.title) : sous-rotation ou acquisition lente",
                        detail: "L’erreur restante (\(format(undershoot))) et le temps d’acquisition (\(String(format: "%.2f", acquisition)) s) sont compatibles avec une \(slice.state.sensitivityParameterLabel.lowercased()) trop basse. Essayez \(Int(current.rounded()) + 8) manuellement, puis mesurez à nouveau.",
                        confidence: min(0.70, 0.32 + undershoot / 90)
                    )
                )
            } else {
                advice.append(
                    ClipSensitivityAdvice(
                        aimState: slice.state,
                        parameterKey: slice.state.sensitivityParameterKey,
                        parameterLabel: slice.state.sensitivityParameterLabel,
                        currentValue: current,
                        suggestedDelta: 0,
                        title: "\(slice.state.title) : pas de correction nette",
                        detail: "Sur ce clip, \(slice.state.sensitivityParameterLabel) \(Int(current.rounded())) ne montre ni dépassement dominant ni sous-rotation nette. Conservez la valeur et collectez un essai A/B/A avant tout changement.",
                        confidence: 0.4
                    )
                )
            }
        }

        if !profile.gyroscopeEnabled || sensitivities.gyroscope <= 0 {
            advice.append(
                ClipSensitivityAdvice(
                    aimState: .unknown,
                    parameterKey: "gyroscope",
                    parameterLabel: "Sensibilité du gyroscope",
                    currentValue: sensitivities.gyroscope,
                    suggestedDelta: 0,
                    title: "Gyroscope à 0 / désactivé",
                    detail: "Le profil est en tactile uniquement. VECTOR ne propose aucun ajustement gyroscopique tant que Sensibilité du gyroscope reste à 0.",
                    confidence: 1
                )
            )
        }

        advice.append(
            ClipSensitivityAdvice(
                aimState: .unknown,
                parameterKey: "protocol",
                parameterLabel: "Protocole",
                currentValue: 0,
                suggestedDelta: 0,
                title: "Recommandation expérimentale",
                detail: "Détecteur : \(diagnostics.detectorLabel). Appliquez toute valeur à la main dans PARAMÈTRES → MODE MJ → SENSIBILITÉ. Une proposition n’est confirmée qu’après des essais répétés et une comparaison A/B/A.",
                confidence: diagnostics.meanConfidence
            )
        )
        return advice
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.1f px", value)
    }
}
