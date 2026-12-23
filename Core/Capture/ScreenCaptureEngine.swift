import Combine
import CoreMedia
import Foundation

#if canImport(ScreenCaptureKit) && !targetEnvironment(simulator)
import ScreenCaptureKit

@MainActor
final class ScreenCaptureEngine: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case requestingPermission
        case starting
        case capturing
        case stopping
        case failed(String)

        var title: String {
            switch self {
            case .idle: "Prêt"
            case .requestingPermission: "Autorisation système"
            case .starting: "Démarrage"
            case .capturing: "Capture active"
            case .stopping: "Arrêt"
            case .failed: "Erreur de capture"
            }
        }

        var isCapturing: Bool {
            if case .capturing = self { return true }
            return false
        }

        var isBusy: Bool {
            switch self {
            case .requestingPermission, .starting, .capturing, .stopping:
                true
            case .idle, .failed:
                false
            }
        }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var sampleCount = 0
    @Published private(set) var capturedFramesPerSecond = 0.0
    @Published var samplingMode: CaptureSamplingMode = .economy

    private var stream: SCStream?
    private var sampleOutput: ScreenSampleOutput?
    private var pickerRequestPending = false
    private let sampleQueue = DispatchQueue(label: "app.vector.capture.samples", qos: .userInitiated)

    override init() {
        super.init()
        SCContentSharingPicker.shared.add(self)
    }

    func requestCapture() {
        guard state == .idle || isFailure else { return }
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

    func stopCapture() {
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

    private var isFailure: Bool {
        if case .failed = state { return true }
        return false
    }

    private func startCapture(using filter: SCContentFilter) async {
        guard pickerRequestPending else { return }
        pickerRequestPending = false
        state = .starting
        sampleCount = 0
        capturedFramesPerSecond = 0

        let configuration = SCStreamConfiguration()
        configuration.capturesAudio = false
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: samplingMode.framesPerSecond)
        configuration.queueDepth = 3

        let nextStream = SCStream(filter: filter, configuration: configuration, delegate: self)
        let output = ScreenSampleOutput { [weak self] count, framesPerSecond in
            Task { @MainActor [weak self] in
                self?.updateSampleStatistics(count: count, framesPerSecond: framesPerSecond)
            }
        }

        do {
            try nextStream.addStreamOutput(output, type: .screen, sampleHandlerQueue: sampleQueue)
            stream = nextStream
            sampleOutput = output
            try await nextStream.startCapture()
            guard self.stream === nextStream else { return }
            state = .capturing
        } catch {
            guard self.stream === nextStream || state == .starting else { return }
            stream = nil
            sampleOutput = nil
            state = .failed("Le système n'a pas démarré la capture : \(error.localizedDescription)")
            SCContentSharingPicker.shared.isActive = false
        }
    }

    private func updateSampleStatistics(count: Int, framesPerSecond: Double) {
        guard count >= sampleCount else { return }
        sampleCount = count
        capturedFramesPerSecond = framesPerSecond
    }

    private func finishCapture() {
        stream = nil
        sampleOutput = nil
        pickerRequestPending = false
        state = .idle
        SCContentSharingPicker.shared.isActive = false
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
            self.state = .failed(message)
            SCContentSharingPicker.shared.isActive = false
        }
    }
}

private final class ScreenSampleOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    private let lock = NSLock()
    private let onUpdate: @Sendable (Int, Double) -> Void
    private var quality = CaptureQuality()
    private var lastPublishedTimestamp: TimeInterval?

    init(onUpdate: @escaping @Sendable (Int, Double) -> Void) {
        self.onUpdate = onUpdate
    }

    nonisolated func stream(
        _ stream: SCStream,
        didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard type == .screen, sampleBuffer.isValid else { return }
        guard CMSampleBufferGetImageBuffer(sampleBuffer) != nil else { return }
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
        quality.recordSample(at: timestamp)
        let shouldPublish = lastPublishedTimestamp.map { timestamp - $0 >= 0.5 } ?? true
        if shouldPublish {
            lastPublishedTimestamp = timestamp
        }
        let count = quality.sampleCount
        let framesPerSecond = quality.estimatedFramesPerSecond
        lock.unlock()

        if shouldPublish {
            onUpdate(count, framesPerSecond)
        }
    }
}

private struct PickerSelection: @unchecked Sendable {
    let filter: SCContentFilter
}
#else
@MainActor
final class ScreenCaptureEngine: ObservableObject {
    enum State: Equatable {
        case idle
        case requestingPermission
        case starting
        case capturing
        case stopping
        case failed(String)

        var title: String {
            switch self {
            case .idle: "Prêt"
            case .requestingPermission: "Autorisation système"
            case .starting: "Démarrage"
            case .capturing: "Capture active"
            case .stopping: "Arrêt"
            case .failed: "Capture indisponible"
            }
        }

        var isCapturing: Bool { false }
        var isBusy: Bool { false }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var sampleCount = 0
    @Published private(set) var capturedFramesPerSecond = 0.0
    @Published var samplingMode: CaptureSamplingMode = .economy

    func requestCapture() {
        state = .failed("ScreenCaptureKit n'est pas disponible dans le simulateur. Testez la capture sur un iPhone iOS 27.")
    }

    func stopCapture() {
        state = .idle
    }
}
#endif
