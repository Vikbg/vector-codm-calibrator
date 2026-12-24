import XCTest
@testable import VECTOR

final class FrenchSensitivityProfileTests: XCTestCase {
    func testViktorPresetMatchesRecordedMultiplayerBaseline() {
        let profile = CODMProfile.viktorMultiplayerDefault()
        XCTAssertEqual(profile.name, "Profil MJ par défaut (Viktor)")
        XCTAssertEqual(profile.playMode, .multiplayer)
        XCTAssertEqual(profile.accelerationMode, .speedAcceleration)
        XCTAssertEqual(profile.accelerationMode.title, "Accélération vitesse")
        XCTAssertEqual(profile.accelerationValue, 246)
        XCTAssertFalse(profile.associateSensitivityWithResolution)
        XCTAssertEqual(profile.sensitivityChangeTiming, .changeAtAimStart)
        XCTAssertEqual(profile.sensitivityChangeTiming.title, "Changer au début de la visée")
        XCTAssertFalse(profile.gyroscopeEnabled)

        let set = profile.multiplayer
        XCTAssertEqual(set.camera, 140)
        XCTAssertEqual(set.firing, 90)
        XCTAssertEqual(set.direction, 90)
        XCTAssertEqual(set.redDotHolographic, 180)
        XCTAssertEqual(set.ads, 100)
        XCTAssertEqual(set.tactical, 140)
        XCTAssertEqual(set.sniper, 85)
        XCTAssertEqual(set.scope3x, 120)
        XCTAssertEqual(set.scope4x, 100)
        XCTAssertEqual(set.scope6x, 60)
        XCTAssertEqual(set.scope8x, 60)
        XCTAssertEqual(set.verticalRotation, 100)
        XCTAssertEqual(set.gyroscope, 0)
    }

    func testFrenchChecklistUsesOfficialMultiplayerLabels() {
        let text = CODMSensitivityChecklist.text(for: .viktorMultiplayerDefault())
        XCTAssertTrue(text.contains("PARAMÈTRES → MODE MJ → SENSIBILITÉ"))
        XCTAssertTrue(text.contains("Mode rotation : Accélération vitesse"))
        XCTAssertTrue(text.contains("Valeur d’accélération : 246"))
        XCTAssertTrue(text.contains("Associer la sensibilité à la résolution : NON"))
        XCTAssertTrue(text.contains("Changer au début de la visée"))
        XCTAssertTrue(text.contains("Sensibilité de la caméra : 140"))
        XCTAssertTrue(text.contains("Sensibilité du tir : 90"))
        XCTAssertTrue(text.contains("Sensibilité de direction : 90"))
        XCTAssertTrue(text.contains("Sensibilité point rouge/holographique : 180"))
        XCTAssertTrue(text.contains("Sensibilité visée : 100"))
        XCTAssertTrue(text.contains("Sensibilité lunette tactique : 140"))
        XCTAssertTrue(text.contains("Sensibilité lunette de tireur d’élite : 85"))
        XCTAssertTrue(text.contains("Lunette tactique X3 : 120"))
        XCTAssertTrue(text.contains("Lunette tactique X4 : 100"))
        XCTAssertTrue(text.contains("Lunette tactique X6 : 60"))
        XCTAssertTrue(text.contains("Lunette tactique X8 : 60"))
        XCTAssertTrue(text.contains("Sensibilité de rotation verticale : 100"))
        XCTAssertTrue(text.contains("Sensibilité du gyroscope : 0"))
        XCTAssertTrue(text.contains("Gyroscope : 0 / désactivé"))
    }

    func testZeroGyroAdviceDoesNotRecommendGyroTweaks() {
        let diagnostics = ClipAimDiagnostics(
            detectorProvenance: .visionCV,
            detectorLabel: DetectorProvenance.visionCV.uiLabel,
            framesProcessed: 12,
            framesWithTarget: 10,
            hipfireFrames: 12,
            adsFrames: 0,
            sniperFrames: 0,
            unknownFrames: 0,
            overall: AimMetricsEngine().report(from: []),
            slices: [
                AimStateSlice(
                    state: .hipfire,
                    sampleCount: 12,
                    framesWithTarget: 10,
                    metrics: AimMetricsEngine().report(from: []),
                    meanOvershoot: 16,
                    meanUndershoot: 4,
                    acquisitionTime: 0.2,
                    trackingStability: 0.6
                )
            ],
            flickEvents: 2,
            meanConfidence: 0.7,
            notes: []
        )
        let advice = ClipDiagnosticAdvisor.advise(
            diagnostics: diagnostics,
            profile: .viktorMultiplayerDefault()
        )
        XCTAssertTrue(advice.contains(where: { $0.parameterKey == "gyroscope" && $0.suggestedDelta == 0 }))
        XCTAssertTrue(advice.contains(where: { $0.detail.contains("tactile uniquement") }))
        XCTAssertFalse(advice.contains(where: { $0.parameterKey == "gyroscope" && $0.suggestedDelta != 0 }))
    }

    func testAccelerationModeTitlesMatchFrenchCODM() {
        XCTAssertEqual(AccelerationMode.fixedSpeed.title, "Vitesse fixe")
        XCTAssertEqual(AccelerationMode.distanceAcceleration.title, "Accélération de distance")
        XCTAssertEqual(AccelerationMode.speedAcceleration.title, "Accélération vitesse")
        XCTAssertEqual(SensitivityChangeTiming.changeGraduallyWhileAiming.title, "Changer progressivement en visant")
        XCTAssertEqual(SensitivityChangeTiming.changeAfterAimAnimation.title, "Changer après l’animation de visée")
    }
}
