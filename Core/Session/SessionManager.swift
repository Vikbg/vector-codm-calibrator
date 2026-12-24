import Combine
import Foundation
import UIKit

enum ClipCalibrationMode: String, CaseIterable, Identifiable {
    case targetBox
    case crosshair

    var id: String { rawValue }

    var title: String {
        switch self {
        case .targetBox: "Boîte cible"
        case .crosshair: "Réticule"
        }
    }
}

struct PendingClipCalibration {
    var url: URL
    var previewImage: UIImage
    var imageSize: CGSize
    var targetBox: PixelRect?
    var crosshairTap: PixelPoint?
}

@MainActor
final class SessionManager: ObservableObject, FrameConsumer {
    @Published private(set) var isAnalyzing = false
    @Published private(set) var latestAnalysis: FrameAnalysis?
    @Published private(set) var latestResult: ExerciseResult?
    @Published private(set) var latestReport: SessionReport?
    @Published private(set) var latestErrorSeries: AimErrorSeries?
    @Published private(set) var importSummary: VideoImportSummary?
    @Published private(set) var sessions: [SessionRecord] = []
    @Published private(set) var privacy = PrivacySettings.default
    @Published private(set) var importedModel: CoreMLModelDescriptor?
    @Published private(set) var detectorStatus = "Vision CV (Cibles & LEDs) actif. Aucun modèle Core ML utilisateur n’est chargé."
    @Published private(set) var benchmarkResults: [DetectorBenchmarkResult] = []
    @Published private(set) var isBenchmarking = false
    @Published var selectedExercise: ExerciseKind = .horizontalTracking
    @Published var lastError: String? = nil
    @Published var manualTarget: PixelRect?
    @Published var crosshairCalibration = CrosshairCalibration()
    @Published var useSyntheticColorDetector = false
    @Published var pendingClip: PendingClipCalibration?
    @Published var clipCalibrationMode: ClipCalibrationMode = .targetBox
    @Published var showManualClipReview = false
    @Published var autoAnalysisProgress = AutoAnalysisProgress.idle
    @Published private(set) var latestDiagnostics: ClipAimDiagnostics?
    @Published private(set) var latestAdvice: [ClipSensitivityAdvice] = []
    @Published var selectedTab: VECTORTab = .dashboard
    @Published var detectorProvenance: DetectorProvenance = .visionCV

    var capture: ScreenCaptureEngine
    let gyroscope: GyroscopeEngine
    let storage: LocalStorage
    let profiles: ProfileManager
    let modelStore: CoreMLModelStore

    private let analyzer = SessionAnalyzer()
    private let videoImport = VideoImportEngine()
    private let exerciseAnalyzer = ExerciseAnalyzer()
    private let reportGenerator = ReportGenerator()
    private let benchmarkEngine = DetectorBenchmarkEngine()
    private var sessionStartedAt: Date?
    private var sessionSource: FrameSourceKind = .liveCapture
    private var gyroSamples: [GyroSample] = []
    private var optimizer = SensitivityOptimizer()
    private var archive = OptimizerArchive.empty
    private var liveCalibration: AngularCalibration?
    private var cancellables = Set<AnyCancellable>()
    private var activeDetector: any TargetDetector = HybridCODMDetector()
    private var importedCoreMLDetector: (any TargetDetector)?

    init(
        capture: ScreenCaptureEngine = ScreenCaptureEngine(),
        gyroscope: GyroscopeEngine = GyroscopeEngine(),
        storage: LocalStorage = LocalStorage(),
        modelStore: CoreMLModelStore = CoreMLModelStore()
    ) {
        self.capture = capture
        self.gyroscope = gyroscope
        self.storage = storage
        self.modelStore = modelStore
        self.profiles = ProfileManager(storage: storage)
        capture.frameConsumer = self
        capture.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        profiles.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    func bootstrap() async {
        await profiles.load()
        if let state = try? await storage.load() {
            archive = state.optimizer
            sessions = state.sessions
            privacy = state.privacy
            privacy.analyticsEnabled = false
            optimizer = SensitivityOptimizer(weights: archive.weights, bounds: archive.bounds)
            for trial in archive.trials {
                optimizer.record(trial: trial)
            }
        }
        await refreshDetectorStatus()
    }

    nonisolated func consume(_ frame: PixelFrame) {
        Task { await self.handleLiveFrame(frame) }
    }

    func startLiveSession() async {
        lastError = nil
        latestResult = nil
        latestReport = nil
        latestErrorSeries = nil
        sessionSource = .liveCapture
        sessionStartedAt = Date()
        await configureAnalyzer()
        if selectedExercise == .gyroscope {
            gyroscope.start()
        }
        capture.requestCapture()
        isAnalyzing = true
    }

    func pauseSession() {
        capture.pauseCapture()
        Task { await analyzer.markInterrupted() }
        gyroscope.stop()
    }

    func resumeSession() async {
        await analyzer.markResumed()
        capture.resumeCapture()
        if selectedExercise == .gyroscope {
            gyroscope.start()
        }
    }

    func stopSession() async {
        capture.stopCapture()
        gyroscope.stop()
        await finalizeSession()
    }

    func prepareImportedClip(from url: URL) async {
        lastError = nil
        do {
            let preview = try await ClipPreviewExtractor.previewFrame(from: url)
            pendingClip = PendingClipCalibration(
                url: url,
                previewImage: ClipPreviewExtractor.uiImage(from: preview),
                imageSize: CGSize(width: preview.pixelFrame.width, height: preview.pixelFrame.height),
                targetBox: manualTarget,
                crosshairTap: nil
            )
            showManualClipReview = false
            autoAnalysisProgress = .idle
            selectedTab = .session
        } catch {
            lastError = error.localizedDescription
        }
    }

    func updatePendingTargetBox(_ rect: PixelRect) {
        pendingClip?.targetBox = rect
        manualTarget = rect
    }

    func updatePendingCrosshair(_ point: PixelPoint) {
        guard var clip = pendingClip else { return }
        clip.crosshairTap = point
        pendingClip = clip
        let offset = FrameCoordinateNormalizer.crosshairOffset(
            tap: point,
            imageWidth: Double(clip.imageSize.width),
            imageHeight: Double(clip.imageSize.height)
        )
        crosshairCalibration.offsetX = offset.offsetX
        crosshairCalibration.offsetY = offset.offsetY
        crosshairCalibration.preferAutomaticDetection = false
    }

    func confirmClipCalibrationAndAnalyze() async {
        guard let clip = pendingClip else { return }
        if let box = clip.targetBox {
            manualTarget = box
        }
        pendingClip = nil
        showManualClipReview = false
        await importVideo(from: clip.url, automatic: false)
    }

    func analyzePendingClipAutomatically() async {
        guard let clip = pendingClip else { return }
        pendingClip = nil
        showManualClipReview = false
        manualTarget = nil
        await importVideo(from: clip.url, automatic: true)
    }

    func openManualClipReview() {
        showManualClipReview = pendingClip != nil
    }

    func cancelClipCalibration() {
        pendingClip = nil
        showManualClipReview = false
        autoAnalysisProgress = .idle
    }

    func importVideo(from url: URL) async {
        await importVideo(from: url, automatic: true)
    }

    func importVideo(from url: URL, automatic: Bool) async {
        lastError = nil
        latestResult = nil
        latestReport = nil
        latestErrorSeries = nil
        latestDiagnostics = nil
        latestAdvice = []
        sessionSource = .importedVideo
        sessionStartedAt = Date()
        isAnalyzing = true
        autoAnalysisProgress = AutoAnalysisProgress(
            isRunning: true,
            framesProcessed: 0,
            targetsFound: 0,
            hipfireFrames: 0,
            adsFrames: 0,
            sniperFrames: 0,
            detectorLabel: detectorProvenance.uiLabel,
            fractionComplete: 0
        )
        capture.stopCapture()
        if automatic {
            manualTarget = nil
        }
        await configureAnalyzer()

        do {
            let summary = try await videoImport.importVideo(
                at: url,
                samplingMode: capture.samplingMode.analysisMode
            ) { frame in
                if let analysis = await self.analyzer.process(frame) {
                    await self.publishAutoProgress(analysis: analysis)
                }
            }
            importSummary = summary
            await refreshLiveSeries()
            await finalizeSession()
            selectedTab = .optimizer
        } catch {
            lastError = error.localizedDescription
            isAnalyzing = false
            autoAnalysisProgress.isRunning = false
        }
    }

    func processSyntheticSequence(_ frames: [PixelFrame]) async -> ExerciseResult? {
        sessionSource = .synthetic
        sessionStartedAt = Date()
        useSyntheticColorDetector = true
        await configureAnalyzer()
        do {
            _ = try await videoImport.processSyntheticFrames(
                frames,
                samplingMode: .highPrecision
            ) { [analyzer] frame in
                _ = await analyzer.process(frame)
            }
            await refreshLiveSeries()
            await finalizeSession()
            return latestResult
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func processAutomaticSyntheticSequence(_ frames: [PixelFrame]) async -> ClipAimDiagnostics? {
        sessionSource = .synthetic
        sessionStartedAt = Date()
        useSyntheticColorDetector = false
        manualTarget = nil
        isAnalyzing = true
        await configureAnalyzer()
        do {
            _ = try await videoImport.processSyntheticFrames(
                frames,
                samplingMode: .highPrecision
            ) { frame in
                if let analysis = await self.analyzer.process(frame) {
                    await self.publishAutoProgress(analysis: analysis)
                }
            }
            await refreshLiveSeries()
            await finalizeSession()
            selectedTab = .optimizer
            return latestDiagnostics
        } catch {
            lastError = error.localizedDescription
            isAnalyzing = false
            return nil
        }
    }

    func importCoreMLModel(from url: URL) async {
        lastError = nil
        do {
            importedModel = try await modelStore.importModel(from: url)
            await refreshDetectorStatus()
        } catch {
            lastError = error.localizedDescription
            await refreshDetectorStatus()
        }
    }

    func removeImportedModel() async {
        try? await modelStore.wipeInstalledModels()
        importedModel = nil
        await refreshDetectorStatus()
    }

    func runDetectorBenchmark() async {
        isBenchmarking = true
        lastError = nil
        let frames = SyntheticBenchmarkFrames.sequence(count: 12)
        var detectors: [any TargetDetector] = [
            ColorBlobDetector(),
            UnavailableCoreMLDetector()
        ]
        let imported = await modelStore.makeDetector()
        if imported.identifier == "coreml-user-imported" {
            detectors.append(imported)
        }
        benchmarkResults = await benchmarkEngine.compare(detectors: detectors, frames: frames)
        isBenchmarking = false
    }

    func deleteHistory() async {
        try? await storage.deleteHistory()
        archive = .empty
        optimizer = SensitivityOptimizer()
        sessions = []
        latestReport = nil
        latestResult = nil
        latestErrorSeries = nil
    }

    func wipeAllLocalData() async {
        try? await storage.deleteAll()
        try? await modelStore.wipeInstalledModels()
        archive = .empty
        optimizer = SensitivityOptimizer()
        sessions = []
        latestReport = nil
        latestResult = nil
        latestErrorSeries = nil
        importedModel = nil
        privacy = .default
        await profiles.load()
        await refreshDetectorStatus()
    }

    func exportLocalJSON() async -> String? {
        do {
            let data = try await storage.exportJSON()
            return String(decoding: data, as: UTF8.self)
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func updatePrivacy(retainImportedVideo: Bool, retainAnalysisFrames: Bool) async {
        privacy.retainImportedVideo = retainImportedVideo
        privacy.retainAnalysisFrames = retainAnalysisFrames
        privacy.analyticsEnabled = false
        try? await storage.updatePrivacy(privacy)
    }

    func sensitivityChecklistText() -> String {
        guard let profile = profiles.activeProfile else {
            return "Aucun profil actif."
        }
        return CODMSensitivityChecklist.text(for: profile)
    }

    func applyViktorPreset() async {
        await profiles.applyViktorMultiplayerPreset()
    }

    var optimizerArchive: OptimizerArchive { archive }

    var currentOptimizer: SensitivityOptimizer { optimizer }

    var angularCalibration: AngularCalibration? { liveCalibration ?? calibrationFromActiveProfile() }

    func session(id: UUID) -> SessionRecord? {
        sessions.first { $0.id == id }
    }

    private func handleLiveFrame(_ frame: PixelFrame) async {
        guard isAnalyzing, capture.state == .capturing else { return }
        if let sample = gyroscope.latestSample {
            gyroSamples.append(sample)
        }
        if let analysis = await analyzer.process(frame) {
            latestAnalysis = analysis
            await refreshLiveSeries()
        }
    }

    private func configureAnalyzer() async {
        gyroSamples.removeAll()
        liveCalibration = calibrationFromActiveProfile()
        await refreshDetectorStatus()

        let detector: any TargetDetector
        if useSyntheticColorDetector {
            detector = ColorBlobDetector()
            detectorProvenance = .synthetic
        } else if manualTarget != nil {
            detector = UnavailableCoreMLDetector()
            detectorProvenance = .manual
        } else {
            detector = activeDetector
            detectorProvenance = (activeDetector as? HybridCODMDetector)?.provenance ?? .visionCV
        }
        await analyzer.configure(
            crosshair: crosshairCalibration,
            calibration: liveCalibration,
            manualTarget: manualTarget,
            detector: detector
        )
    }

    private func refreshDetectorStatus() async {
        importedModel = await modelStore.descriptor()
        let loaded = await modelStore.makeDetector()
        importedCoreMLDetector = loaded.identifier == "coreml-user-imported" ? loaded : nil
        activeDetector = HybridCODMDetector(coreML: importedCoreMLDetector)
        detectorProvenance = (activeDetector as? HybridCODMDetector)?.provenance ?? .visionCV
        if importedModel != nil, importedCoreMLDetector != nil {
            detectorStatus = "Core ML + Vision CV (Cibles & LEDs). Modèle utilisateur \(importedModel?.fileName ?? "modèle") chargé. Dispatch Core ML automatique CPU/GPU/Neural Engine. Aucune exactitude CODM n’est revendiquée."
        } else if importedModel != nil {
            detectorStatus = "Le fichier importé n’a pas pu être chargé. Repli honnête : Vision CV (Cibles & LEDs), sans prétendre qu’un réseau Core ML a tourné."
            importedModel = nil
            importedCoreMLDetector = nil
            activeDetector = HybridCODMDetector()
            detectorProvenance = .visionCV
        } else {
            detectorStatus = "Vision CV (Cibles & LEDs) actif. Aucun modèle Core ML utilisateur n’est chargé, donc aucun réseau neuronal n’est exécuté."
        }
    }

    private func refreshLiveSeries() async {
        let snapshot = await analyzer.snapshot()
        var engine = AimMetricsEngine()
        engine.calibration = liveCalibration
        latestErrorSeries = engine.errorSeries(from: snapshot.samples)
    }

    private func calibrationFromActiveProfile() -> AngularCalibration? {
        guard let profile = profiles.activeProfile, profile.fieldOfView > 1, profile.device.screenWidth > 1 else {
            return nil
        }
        let width = profile.device.screenWidth
        let height = max(profile.device.screenHeight, 1)
        let horizontal = profile.fieldOfView
        let vertical = 2 * atan(tan(horizontal * .pi / 360) * (height / width)) * 180 / .pi
        return AngularCalibration(
            horizontalFOVDegrees: horizontal,
            verticalFOVDegrees: vertical,
            imageWidth: width,
            imageHeight: height
        )
    }

    private func finalizeSession() async {
        let snapshot = await analyzer.snapshot()
        let regularity = 1.0
        var engine = AimMetricsEngine()
        engine.calibration = calibrationFromActiveProfile()

        var analyzerForExercise = exerciseAnalyzer
        analyzerForExercise.metricsEngine = engine
        let result = analyzerForExercise.analyze(
            exercise: selectedExercise,
            samples: snapshot.samples,
            cameraYawDegrees: snapshot.yaw,
            gyroSamples: gyroSamples,
            timestampRegularity: regularity
        )
        latestResult = result
        latestErrorSeries = engine.errorSeries(from: snapshot.samples)
        let diagnostics = await analyzer.diagnostics()
        latestDiagnostics = diagnostics
        detectorProvenance = diagnostics.detectorProvenance
        latestAdvice = ClipDiagnosticAdvisor.advise(
            diagnostics: diagnostics,
            profile: profiles.activeProfile ?? CODMProfile.viktorMultiplayerDefault()
        )
        autoAnalysisProgress = AutoAnalysisProgress(
            isRunning: false,
            framesProcessed: diagnostics.framesProcessed,
            targetsFound: diagnostics.framesWithTarget,
            hipfireFrames: diagnostics.hipfireFrames,
            adsFrames: diagnostics.adsFrames,
            sniperFrames: diagnostics.sniperFrames,
            detectorLabel: diagnostics.detectorLabel,
            fractionComplete: 1
        )

        let started = sessionStartedAt ?? Date()
        let ended = Date()
        let profile = profiles.activeProfile ?? CODMProfile.makeDefault()
        let record = SessionRecord(
            id: UUID(),
            startedAt: started,
            endedAt: ended,
            exercise: selectedExercise,
            profileID: profile.id,
            sensitivitySnapshot: profile.activeSensitivities,
            metrics: result.metrics,
            source: sessionSource,
            notes: (result.notes + (latestDiagnostics?.notes ?? []) + latestAdvice.map(\.title)).joined(separator: " "),
            errorSeries: latestErrorSeries
        )

        archive.behavior.update(
            with: result,
            optic: profile.metadata.opticName,
            mode: profile.playMode
        )

        let dominantState = dominantAimState(from: latestDiagnostics)
        let trial = OptimizationTrial(
            id: UUID(),
            date: ended,
            parameterKey: dominantState.sensitivityParameterKey,
            sensitivity: profile.activeSensitivities.value(for: dominantState.sensitivityParameterKey) ?? profile.activeSensitivities.direction,
            cost: result.normalizedCost,
            noise: max(0.02, 1 - result.metrics.reliability.score),
            phase: archive.trials.isEmpty ? .baselineA : .candidateB,
            exercise: selectedExercise
        )
        archive.trials.append(trial)
        optimizer.record(trial: trial)

        let parameterKey = dominantState.sensitivityParameterKey
        let parameterLabel = dominantState.sensitivityParameterLabel
        let currentValue = profile.activeSensitivities.value(for: parameterKey) ?? profile.activeSensitivities.camera
        let recommendation = optimizer.recommend(
            parameterKey: parameterKey,
            parameterLabel: parameterLabel,
            currentValue: currentValue,
            latestResults: [result],
            trials: archive.trials
        )
        if let recommendation {
            archive.recommendations.append(recommendation)
        }

        let report = reportGenerator.makeReport(
            session: record,
            result: result,
            recommendation: recommendation
        )
        latestReport = report

        do {
            var state = try await storage.load()
            state.sessions.append(record)
            state.optimizer = archive
            state.profiles = profiles.profiles
            state.activeProfileID = profiles.activeProfileID
            state.privacy = privacy
            try await storage.save(state)
            sessions = state.sessions
        } catch {
            lastError = "Impossible d’enregistrer la session locale : \(error.localizedDescription)"
        }

        isAnalyzing = false
        sessionStartedAt = nil
        autoAnalysisProgress.isRunning = false
    }

    private func dominantAimState(from diagnostics: ClipAimDiagnostics?) -> AimState {
        guard let diagnostics else { return .hipfire }
        let ranked: [(AimState, Int)] = [
            (.hipfire, diagnostics.hipfireFrames),
            (.ads, diagnostics.adsFrames),
            (.sniperScope, diagnostics.sniperFrames)
        ]
        return ranked.max(by: { $0.1 < $1.1 })?.0 ?? .hipfire
    }

    private func publishAutoProgress(analysis: FrameAnalysis) async {
        autoAnalysisProgress.framesProcessed += 1
        if !analysis.target.lost {
            autoAnalysisProgress.targetsFound += 1
        }
        switch analysis.aimState.state {
        case .hipfire: autoAnalysisProgress.hipfireFrames += 1
        case .ads: autoAnalysisProgress.adsFrames += 1
        case .sniperScope: autoAnalysisProgress.sniperFrames += 1
        case .unknown: break
        }
        autoAnalysisProgress.detectorLabel = analysis.detectorProvenance.uiLabel
        autoAnalysisProgress.fractionComplete = min(0.95, Double(autoAnalysisProgress.framesProcessed) / 180)
        latestAnalysis = analysis
    }
}

enum VECTORTab: String, Hashable, Sendable {
    case dashboard
    case session
    case calibration
    case optimizer
    case profile
}

struct AutoAnalysisProgress: Equatable, Sendable {
    var isRunning: Bool
    var framesProcessed: Int
    var targetsFound: Int
    var hipfireFrames: Int
    var adsFrames: Int
    var sniperFrames: Int
    var detectorLabel: String
    var fractionComplete: Double

    static let idle = AutoAnalysisProgress(
        isRunning: false,
        framesProcessed: 0,
        targetsFound: 0,
        hipfireFrames: 0,
        adsFrames: 0,
        sniperFrames: 0,
        detectorLabel: DetectorProvenance.visionCV.uiLabel,
        fractionComplete: 0
    )
}
