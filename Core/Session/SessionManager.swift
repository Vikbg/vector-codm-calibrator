import Combine
import Foundation

@MainActor
final class SessionManager: ObservableObject, FrameConsumer {
    @Published private(set) var isAnalyzing = false
    @Published private(set) var latestAnalysis: FrameAnalysis?
    @Published private(set) var latestResult: ExerciseResult?
    @Published private(set) var latestReport: SessionReport?
    @Published private(set) var importSummary: VideoImportSummary?
    @Published var selectedExercise: ExerciseKind = .horizontalTracking
    @Published var lastError: String? = nil
    @Published var manualTarget: PixelRect?
    @Published var crosshairCalibration = CrosshairCalibration()
    @Published var useSyntheticColorDetector = false

    var capture: ScreenCaptureEngine
    let gyroscope: GyroscopeEngine
    let storage: LocalStorage
    let profiles: ProfileManager

    private let analyzer = SessionAnalyzer()
    private let videoImport = VideoImportEngine()
    private let exerciseAnalyzer = ExerciseAnalyzer()
    private let reportGenerator = ReportGenerator()
    private var sessionStartedAt: Date?
    private var sessionSource: FrameSourceKind = .liveCapture
    private var gyroSamples: [GyroSample] = []
    private var optimizer = SensitivityOptimizer()
    private var archive = OptimizerArchive.empty
    private var cancellables = Set<AnyCancellable>()

    init(
        capture: ScreenCaptureEngine = ScreenCaptureEngine(),
        gyroscope: GyroscopeEngine = GyroscopeEngine(),
        storage: LocalStorage = LocalStorage()
    ) {
        self.capture = capture
        self.gyroscope = gyroscope
        self.storage = storage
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
            optimizer = SensitivityOptimizer(weights: archive.weights, bounds: archive.bounds)
            for trial in archive.trials {
                optimizer.record(trial: trial)
            }
        }
    }

    nonisolated func consume(_ frame: PixelFrame) {
        Task { await self.handleLiveFrame(frame) }
    }

    func startLiveSession() async {
        lastError = nil
        latestResult = nil
        latestReport = nil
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

    func importVideo(from url: URL) async {
        lastError = nil
        latestResult = nil
        latestReport = nil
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
            await finalizeSession()
            return latestResult
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func deleteHistory() async {
        try? await storage.deleteHistory()
        archive = .empty
        optimizer = SensitivityOptimizer()
        latestReport = nil
        latestResult = nil
    }

    var optimizerArchive: OptimizerArchive { archive }

    private func handleLiveFrame(_ frame: PixelFrame) async {
        guard isAnalyzing, capture.state == .capturing else { return }
        if let sample = gyroscope.latestSample {
            gyroSamples.append(sample)
        }
        if let analysis = await analyzer.process(frame) {
            latestAnalysis = analysis
        }
    }

    private func configureAnalyzer() async {
        gyroSamples.removeAll()
        let profile = profiles.activeProfile
        let calibration: AngularCalibration?
        if let profile, profile.fieldOfView > 1, profile.device.screenWidth > 1 {
            let width = profile.device.screenWidth
            let height = max(profile.device.screenHeight, 1)
            let horizontal = profile.fieldOfView
            let vertical = 2 * atan(tan(horizontal * .pi / 360) * (height / width)) * 180 / .pi
            calibration = AngularCalibration(
                horizontalFOVDegrees: horizontal,
                verticalFOVDegrees: vertical,
                imageWidth: width,
                imageHeight: height
            )
        } else {
            calibration = nil
        }

        let detector: any TargetDetector = useSyntheticColorDetector
            ? ColorBlobDetector()
            : UnavailableCoreMLDetector()
        await analyzer.configure(
            crosshair: crosshairCalibration,
            calibration: calibration,
            manualTarget: manualTarget,
            detector: detector
        )
    }

    private func finalizeSession() async {
        let snapshot = await analyzer.snapshot()
        let regularity = 1.0
        var engine = AimMetricsEngine()
        if let profile = profiles.activeProfile, profile.device.screenWidth > 1 {
            let width = profile.device.screenWidth
            let height = max(profile.device.screenHeight, 1)
            let horizontal = profile.fieldOfView
            let vertical = 2 * atan(tan(horizontal * .pi / 360) * (height / width)) * 180 / .pi
            engine.calibration = AngularCalibration(
                horizontalFOVDegrees: horizontal,
                verticalFOVDegrees: vertical,
                imageWidth: width,
                imageHeight: height
            )
        }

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
            notes: result.notes.joined(separator: " ")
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
            try await storage.save(state)
        } catch {
            lastError = "Impossible d’enregistrer la session locale : \(error.localizedDescription)"
        }

        isAnalyzing = false
        sessionStartedAt = nil
    }
}
