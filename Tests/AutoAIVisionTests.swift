import XCTest
@testable import VECTOR

final class AutoAIVisionTests: XCTestCase {
    func testBullseyeDetectorFindsConcentricTargetsAndRejectsHUDNoise() {
        let detector = TrainingRangeBullseyeDetector()
        let centers = [
            PixelPoint(x: 70, y: 48),
            PixelPoint(x: 128, y: 62),
            PixelPoint(x: 176, y: 44)
        ]
        var hits = 0
        var centerErrors: [Double] = []
        for center in centers {
            let frame = AutoAISyntheticFrames.bullseyeFrame(centers: [center], radius: 16)
            let found = detector.detect(in: frame)
            if let best = found.min(by: { $0.center.distance(to: center) < $1.center.distance(to: center) }) {
                let error = best.center.distance(to: center)
                centerErrors.append(error)
                if error <= 6 { hits += 1 }
            }
        }
        XCTAssertGreaterThanOrEqual(hits, 2, "Hit rate too low: \(hits)/\(centers.count), errors \(centerErrors)")
        XCTAssertFalse(centerErrors.isEmpty)
        XCTAssertLessThan(centerErrors.reduce(0, +) / Double(centerErrors.count), 8)

        let noise = detector.detect(in: AutoAISyntheticFrames.noiseAndHUDFrame())
        XCTAssertTrue(noise.isEmpty, "HUD/noise produced false bullseyes: \(noise)")
    }

    func testRedShoulderLEDDetectorFindsCompactEnemyMarkers() {
        let detector = CODMRedShoulderLEDDetector()
        let bot = PixelPoint(x: 132, y: 58)
        let frame = AutoAISyntheticFrames.ledBotFrame(botCenter: bot)
        let found = detector.detect(in: frame)
        XCTAssertFalse(found.isEmpty, "Expected at least one red-shoulder LED bot")
        if let best = found.min(by: { $0.center.distance(to: bot) < $1.center.distance(to: bot) }) {
            XCTAssertLessThan(best.center.distance(to: PixelPoint(x: bot.x, y: bot.y + 10)), 28)
            XCTAssertGreaterThan(best.confidence, 0.35)
        }

        let bullseyeOnly = AutoAISyntheticFrames.bullseyeFrame(centers: [PixelPoint(x: 120, y: 60)], radius: 16)
        let ledOnBullseye = detector.detect(in: bullseyeOnly)
        XCTAssertTrue(ledOnBullseye.isEmpty, "Bullseye rings must not be labeled as shoulder LEDs")
    }

    func testSniperScopeClassifierSeparatesVignetteFromHipfire() {
        let classifier = AimStateClassifier()
        let sniper = classifier.classify(in: AutoAISyntheticFrames.sniperScopeFrame())
        let goldScope = classifier.classify(in: AutoAISyntheticFrames.goldSniperScopeFrame())
        let hipfire = classifier.classify(in: AutoAISyntheticFrames.hipfireFrame())
        XCTAssertEqual(sniper.state, .sniperScope)
        XCTAssertGreaterThan(sniper.confidence, 0.55)
        XCTAssertEqual(goldScope.state, .sniperScope)
        XCTAssertGreaterThan(goldScope.confidence, 0.55)
        XCTAssertEqual(hipfire.state, .hipfire)
        XCTAssertNotEqual(hipfire.state, .sniperScope)
    }

    func testHybridDetectorLabelsVisionCVWhenNoCoreMLModelIsLoaded() async {
        let detector = HybridCODMDetector()
        XCTAssertEqual(detector.identifier, "vision-cv-targets-leds")
        XCTAssertEqual(detector.provenance, .visionCV)
        XCTAssertEqual(detector.uiLabel, "Vision CV (Cibles & LEDs)")
        XCTAssertFalse(detector.coreMLLoaded)
        let frame = AutoAISyntheticFrames.bullseyeFrame(centers: [PixelPoint(x: 120, y: 60)])
        let detections = await detector.detect(in: frame)
        XCTAssertFalse(detections.isEmpty)
        XCTAssertTrue(detections.allSatisfy { $0.provenance == .visionCV })
        XCTAssertFalse(detections.contains(where: { $0.provenance == .coreML }))
    }

    @MainActor
    func testAutomaticClipPipelineFeedsDiagnosticsAndOptimizer() async {
        let session = SessionManager(
            storage: LocalStorage(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true))
        )
        await session.bootstrap()
        let frames = AutoAISyntheticFrames.trackingSequence(count: 10)
        let diagnostics = await session.processAutomaticSyntheticSequence(frames)
        XCTAssertNotNil(diagnostics)
        XCTAssertEqual(diagnostics?.detectorProvenance, .visionCV)
        XCTAssertEqual(diagnostics?.detectorLabel, "Vision CV (Cibles & LEDs)")
        XCTAssertGreaterThan(diagnostics?.framesProcessed ?? 0, 0)
        XCTAssertGreaterThan(diagnostics?.framesWithTarget ?? 0, 0)
        XCTAssertNotNil(session.latestErrorSeries)
        XCTAssertFalse(session.latestAdvice.isEmpty)
        XCTAssertEqual(session.selectedTab, .optimizer)
        XCTAssertFalse(session.optimizerArchive.trials.isEmpty)
        XCTAssertTrue(session.latestAdvice.contains(where: { $0.parameterKey == "gyroscope" }))
        XCTAssertTrue(session.detectorStatus.contains("Vision CV"))
        XCTAssertFalse(session.detectorStatus.localizedCaseInsensitiveContains("réseau Core ML a tourné"))
    }
}
