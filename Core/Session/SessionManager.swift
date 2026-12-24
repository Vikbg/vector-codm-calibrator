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
    @Published private(set) var detectorStatus = "Aucun modèle Core ML utilisateur. Repli honnête : aucune détection automatique CODM."
    @Published private(set) var benchmarkResults: [DetectorBenchmarkResult] = []
    @Published private(set) var isBenchmarking = false
    @Published var selectedExercise: ExerciseKind = .horizontalTracking
    @Published var lastError: String? = nil
    @Published var manualTarget: PixelRect?
    @Published var crosshairCalibration = CrosshairCalibration()
    @Published var useSyntheticColorDetector = false
    @Published var pendingClip: PendingClipCalibration?
    @Published var clipCalibrationMode: ClipCalibrationMode = .targetBox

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
    private var activeDetector: any TargetDetector = UnavailableCoreMLDetector()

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
        await importVideo(from: clip.url)
    }

    func cancelClipCalibration() {
        pendingClip = nil
    }

    func importVideo(from url: URL) async {
        lastError = nil
        latestResult = nil
        latestReport = nil
        latestErrorSeries = nil
        sessionSource = .importedVideo
        sessionStartedAt = Date()
        isAnalyzing = true
        capture.stopCapture()
        await configureAnalyzer()

        do {
            let summary = try await videoImport.importVideo(
                at: url,
                samplingMode: capture.samplingMode.analysisMode
            ) { [analyzer] frame in
                _ = await analyzer.process(frame)
            }
            importSummary = summary
            await refreshLiveSeries()
            await finalizeSession()
        } catch {
            lastError = error.localizedDescription
            isAnalyzing = false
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
        var lines = [
            "VECTOR — checklist de sensibilités CODM",
            "Profil : \(profile.name)",
            "Mode : \(profile.playMode.title)",
            "FOV : \(Int(profile.fieldOfView))",
            "Les modifications dans CODM restent manuelles. VECTOR ne change aucun réglage du jeu.",
            ""
        ]
        for item in profile.activeSensitivities.labeledValues {
            lines.append("\(item.label) : \(Int(item.value.rounded()))")
        }
        return lines.joined(separator: "\n")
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
        } else {
            detector = activeDetector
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
        activeDetector = await modelStore.makeDetector()
        if importedModel != nil, activeDetector.identifier == "coreml-user-imported" {
            detectorStatus = "Modèle utilisateur chargé (\(importedModel?.fileName ?? "modèle")). Dispatch Core ML automatique CPU/GPU/Neural Engine. Aucune exactitude CODM n’est revendiquée."
        } else if importedModel != nil {
            detectorStatus = "Le fichier importé n’a pas pu être chargé. Repli : UnavailableCoreMLDetector."
            importedModel = nil
        } else {
            detectorStatus = "Aucun modèle Core ML utilisateur. Repli honnête : aucune détection automatique CODM."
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
            notes: result.notes.joined(separator: " "),
            errorSeries: latestErrorSeries
        )

        archive.behavior.update(
            with: result,
            optic: profile.metadata.opticName,
            mode: profile.playMode
        )

        let trial = OptimizationTrial(
            id: UUID(),
            date: ended,
            parameterKey: "camera",
            sensitivity: profile.activeSensitivities.camera,
            cost: result.normalizedCost,
            noise: max(0.02, 1 - result.metrics.reliability.score),
            phase: archive.trials.isEmpty ? .baselineA : .candidateB,
            exercise: selectedExercise
        )
        archive.trials.append(trial)
        optimizer.record(trial: trial)

        let recommendation = optimizer.recommend(
            parameterKey: "camera",
            parameterLabel: "Sensibilité caméra",
            currentValue: profile.activeSensitivities.camera,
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
    }
}
