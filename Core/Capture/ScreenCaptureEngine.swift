import Combine
import CoreMedia
import CoreVideo
import Foundation

protocol FrameConsumer: AnyObject, Sendable {
    func consume(_ frame: PixelFrame)
}

#if canImport(ScreenCaptureKit) && !targetEnvironment(simulator)
import ScreenCaptureKit

@MainActor
final class ScreenCaptureEngine: NSObject, ObservableObject {
    @Published private(set) var state: CaptureSessionState = .idle
    @Published private(set) var sampleCount = 0
    @Published private(set) var capturedFramesPerSecond = 0.0
    @Published private(set) var analyzedFramesPerSecond = 0.0
    @Published private(set) var telemetry = SystemTelemetry.empty
    @Published var samplingMode: CaptureSamplingMode = .economy {
        didSet { sampleOutput?.updateSamplingMode(samplingMode) }
    }

    weak var frameConsumer: FrameConsumer?

    private var stream: SCStream?
    private var sampleOutput: ScreenSampleOutput?
    private var pickerRequestPending = false
    private let sampleQueue = DispatchQueue(label: "app.vector.capture.samples", qos: .userInitiated)
    private var telemetryTimer: Timer?

    override init() {
        super.init()
        SCContentSharingPicker.shared.add(self)
    }

    func requestCapture() {
        guard state == .idle || isRecoverable else { return }
        guard !pickerRequestPending, stream == nil else { return }

        pickerRequestPending = true
        state = .requestingPermission

        var configuration = SCContentSharingPickerConfiguration()
        configuration.showsMicrophoneControl = false
        configuration.showsCameraControl = false

        let picker = SCContentSharingPicker.shared
        picker.defaultConfiguration = configuration
        picker.isActive = true
        picker.present()
    }

    func pauseCapture() {
        guard state == .capturing else { return }
        sampleOutput?.setPaused(true)
        state = .paused
        refreshTelemetry()
    }

    func resumeCapture() {
        guard state == .paused, stream != nil else { return }
        sampleOutput?.setPaused(false)
        state = .capturing
        refreshTelemetry()
    }

    func stopCapture() {
        telemetryTimer?.invalidate()
        telemetryTimer = nil

        guard let stream else {
            pickerRequestPending = false
            state = .idle
            SCContentSharingPicker.shared.isActive = false
            return
        }

        state = .stopping
        Task {
            do {
                try await stream.stopCapture()
                guard self.stream === stream else { return }
                finishCapture()
            } catch {
                guard self.stream === stream else { return }
                state = .failed("Impossible d'arrêter proprement la capture : \(error.localizedDescription)")
                self.stream = nil
                sampleOutput = nil
                SCContentSharingPicker.shared.isActive = false
            }
        }
    }

    private var isRecoverable: Bool {
        switch state {
        case .failed, .interrupted: true
        default: false
        }
    }

    private func startCapture(using filter: SCContentFilter) async {
        guard pickerRequestPending else { return }
        pickerRequestPending = false
        state = .starting
        sampleCount = 0
        capturedFramesPerSecond = 0
        analyzedFramesPerSecond = 0

        let configuration = SCStreamConfiguration()
        // capturesAudio defaults to false. Microphone stays off unless the picker enables it.
        configuration.capturesAudio = false
        // minimumFrameInterval and queueDepth are documented for macOS / Mac Catalyst.
        // iOS 27 analysis rate is enforced by AdaptiveSampler after frames arrive.
        if samplingMode == .economy {
            configuration.width = 1280
            configuration.height = 720
            configuration.scalesToFit = true
        }

        let nextStream = SCStream(filter: filter, configuration: configuration, delegate: self)
        let output = ScreenSampleOutput(samplingMode: samplingMode) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handle(event)
            }
        }
        output.setConsumer(frameConsumer)

        do {
            try nextStream.addStreamOutput(output, type: .screen, sampleHandlerQueue: sampleQueue)
            stream = nextStream
            sampleOutput = output
            try await nextStream.startCapture()
            guard self.stream === nextStream else { return }
            state = .capturing
            startTelemetryTimer()
        } catch {
            guard self.stream === nextStream || state == .starting else { return }
            stream = nil
            sampleOutput = nil
            state = .failed("Le système n'a pas démarré la capture : \(error.localizedDescription)")
            SCContentSharingPicker.shared.isActive = false
        }
    }

    private func handle(_ event: ScreenSampleOutput.Event) {
        switch event {
        case let .statistics(count, capturedFPS, analyzedFPS):
            if count >= sampleCount {
                sampleCount = count
                capturedFramesPerSecond = capturedFPS
                analyzedFramesPerSecond = analyzedFPS
            }
            refreshTelemetry()
        }
    }

    private func startTelemetryTimer() {
        telemetryTimer?.invalidate()
        telemetryTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshTelemetry()
            }
        }
        refreshTelemetry()
    }

    private func refreshTelemetry() {
        telemetry = SystemTelemetry.current(
            capturedFramesPerSecond: capturedFramesPerSecond,
            analyzedFramesPerSecond: analyzedFramesPerSecond,
            capturedSampleCount: sampleCount,
            analyzedSampleCount: sampleOutput?.analyzedCount ?? 0,
            droppedForSamplingCount: sampleOutput?.droppedCount ?? 0
        )
    }

    private func finishCapture() {
        telemetryTimer?.invalidate()
        telemetryTimer = nil
        stream = nil
        sampleOutput = nil
        pickerRequestPending = false
        state = .idle
        SCContentSharingPicker.shared.isActive = false
        refreshTelemetry()
    }
}

extension ScreenCaptureEngine: @preconcurrency SCContentSharingPickerObserver {
    nonisolated func contentSharingPicker(
        _ picker: SCContentSharingPicker,
        didUpdateWith filter: SCContentFilter,
        for stream: SCStream?
    ) {
        let selection = PickerSelection(filter: filter)
        Task { @MainActor [weak self, selection] in
            await self?.startCapture(using: selection.filter)
        }
    }

    nonisolated func contentSharingPicker(
        _ picker: SCContentSharingPicker,
        didCancelFor stream: SCStream?
    ) {
        Task { @MainActor [weak self] in
            guard let self, self.pickerRequestPending else { return }
            self.pickerRequestPending = false
            self.state = .idle
            SCContentSharingPicker.shared.isActive = false
        }
    }

    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        let message = "Le sélecteur système a échoué : \(error.localizedDescription)"
        Task { @MainActor [weak self] in
            guard let self, self.pickerRequestPending else { return }
            self.pickerRequestPending = false
            self.state = .failed(message)
            SCContentSharingPicker.shared.isActive = false
        }
    }
}

extension ScreenCaptureEngine: @preconcurrency SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        let streamIdentifier = ObjectIdentifier(stream)
        let message = "La capture a été interrompue par le système : \(error.localizedDescription)"
        Task { @MainActor [weak self] in
            guard let self, self.stream.map(ObjectIdentifier.init) == streamIdentifier else { return }
            self.stream = nil
            self.sampleOutput = nil
            self.pickerRequestPending = false
            self.telemetryTimer?.invalidate()
            self.telemetryTimer = nil
            self.state = .interrupted(message)
            SCContentSharingPicker.shared.isActive = false
        }
    }
}

private final class ScreenSampleOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    enum Event: Sendable {
        case statistics(count: Int, capturedFPS: Double, analyzedFPS: Double)
    }

    private let lock = NSLock()
    private let onUpdate: @Sendable (Event) -> Void
    private var capturedQuality = CaptureQuality()
    private var analyzedQuality = CaptureQuality()
    private var sampler: AdaptiveSampler
    private var paused = false
    private var lastPublishedTimestamp: TimeInterval?
    private weak var consumer: FrameConsumer?
    private(set) var analyzedCount = 0
    private(set) var droppedCount = 0

    func setConsumer(_ consumer: FrameConsumer?) {
        lock.lock()
        self.consumer = consumer
        lock.unlock()
    }

    init(samplingMode: CaptureSamplingMode, onUpdate: @escaping @Sendable (Event) -> Void) {
        self.onUpdate = onUpdate
        self.sampler = AdaptiveSampler(targetFramesPerSecond: samplingMode.analysisMode.analysisFramesPerSecond)
    }

    func updateSamplingMode(_ mode: CaptureSamplingMode) {
        lock.lock()
        sampler = AdaptiveSampler(targetFramesPerSecond: mode.analysisMode.analysisFramesPerSecond)
        lock.unlock()
    }

    func setPaused(_ paused: Bool) {
        lock.lock()
        self.paused = paused
        lock.unlock()
    }

    nonisolated func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen, sampleBuffer.isValid else { return }
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(
            sampleBuffer,
            createIfNecessary: false
        ) as? [[SCStreamFrameInfo: Any]],
              let frameInfo = attachments.first,
              let rawStatus = frameInfo[.status]
        else {
            return
        }

        let frameStatus: SCFrameStatus?
        if let status = rawStatus as? SCFrameStatus {
            frameStatus = status
        } else if let rawValue = rawStatus as? Int {
            frameStatus = SCFrameStatus(rawValue: rawValue)
        } else {
            frameStatus = nil
        }
        guard frameStatus == .complete || frameStatus == .started else { return }

        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard timestamp.isFinite else { return }

        lock.lock()
        capturedQuality.recordSample(at: timestamp)
        let isPaused = paused
        let shouldAnalyze = !isPaused && sampler.shouldAnalyze(timestamp: timestamp)
        if shouldAnalyze {
            analyzedQuality.recordSample(at: timestamp)
            analyzedCount = analyzedQuality.sampleCount
        } else if !isPaused {
            droppedCount = sampler.rejectedCount
        }
        let shouldPublish = lastPublishedTimestamp.map { timestamp - $0 >= 0.5 } ?? true
        if shouldPublish {
            lastPublishedTimestamp = timestamp
        }
        let count = capturedQuality.sampleCount
        let capturedFPS = capturedQuality.estimatedFramesPerSecond
        let analyzedFPS = analyzedQuality.estimatedFramesPerSecond
        lock.unlock()

        if shouldAnalyze, let copied = PixelBufferCopy.copy(imageBuffer),
           let frame = PixelFrame(buffer: copied, timestamp: timestamp, source: .liveCapture) {
            lock.lock()
            let consumer = self.consumer
            lock.unlock()
            consumer?.consume(frame)
        }

        if shouldPublish {
            onUpdate(.statistics(count: count, capturedFPS: capturedFPS, analyzedFPS: analyzedFPS))
        }
    }
}

private struct PickerSelection: @unchecked Sendable {
    let filter: SCContentFilter
}
#else
@MainActor
final class ScreenCaptureEngine: ObservableObject {
    @Published private(set) var state: CaptureSessionState = .idle
    @Published private(set) var sampleCount = 0
    @Published private(set) var capturedFramesPerSecond = 0.0
    @Published private(set) var analyzedFramesPerSecond = 0.0
    @Published private(set) var telemetry = SystemTelemetry.empty
    @Published var samplingMode: CaptureSamplingMode = .economy

    weak var frameConsumer: FrameConsumer?

    func requestCapture() {
        state = .failed("ScreenCaptureKit n'est pas disponible dans le simulateur. Importez une vidéo ou testez la capture sur un iPhone iOS 27.")
        telemetry = SystemTelemetry.current(
            capturedFramesPerSecond: 0,
            analyzedFramesPerSecond: 0,
            capturedSampleCount: 0,
            analyzedSampleCount: 0,
            droppedForSamplingCount: 0
        )
    }

    func pauseCapture() {}

    func resumeCapture() {}

    func stopCapture() {
        state = .idle
    }
}
#endif
