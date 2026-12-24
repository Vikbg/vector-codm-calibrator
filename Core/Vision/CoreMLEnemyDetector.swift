import CoreML
import CoreVideo
import Foundation
import Vision

enum CoreMLLoadError: Error, LocalizedError, Equatable {
    case missingModel
    case unsupportedFormat(String)
    case invalidModel(String)
    case compilationFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingModel:
            "Aucun modèle Core ML n’est installé dans le stockage local."
        case .unsupportedFormat(let ext):
            "Format de modèle non pris en charge : \(ext). Utilisez .mlmodelc ou .mlpackage."
        case .invalidModel(let message):
            "Modèle Core ML invalide : \(message)"
        case .compilationFailed(let message):
            "Compilation du modèle impossible : \(message)"
        }
    }
}

enum CoreMLComputePolicy {
    /// Lets Core ML dispatch across CPU, GPU, and Neural Engine.
    /// VECTOR never claims manual pinning of a Neural Engine core.
    static let computeUnits: MLComputeUnits = .all

    static func makeConfiguration() -> MLModelConfiguration {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = computeUnits
        return configuration
    }
}

struct CoreMLModelDescriptor: Equatable, Sendable {
    var fileName: String
    var format: String
    var compiledPath: String
    var loadedAt: Date
}

/// Loads a user-supplied compiled `.mlmodelc` or `.mlpackage` from local storage.
enum CoreMLModelLoader {
    static let supportedExtensions: Set<String> = ["mlmodelc", "mlpackage", "mlmodel"]

    static func loadModel(from url: URL) async throws -> MLModel {
        let ext = url.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else {
            throw CoreMLLoadError.unsupportedFormat(ext.isEmpty ? url.lastPathComponent : ext)
        }

        let compiledURL: URL
        if ext == "mlmodelc" {
            compiledURL = url
        } else {
            do {
                compiledURL = try await MLModel.compileModel(at: url)
            } catch {
                throw CoreMLLoadError.compilationFailed(error.localizedDescription)
            }
        }

        do {
            return try MLModel(contentsOf: compiledURL, configuration: CoreMLComputePolicy.makeConfiguration())
        } catch {
            throw CoreMLLoadError.invalidModel(error.localizedDescription)
        }
    }

    static func makeVisionModel(from model: MLModel) throws -> VNCoreMLModel {
        do {
            return try VNCoreMLModel(for: model)
        } catch {
            throw CoreMLLoadError.invalidModel(error.localizedDescription)
        }
    }
}

/// Real on-device Core ML detector. Returns no boxes when the model is absent or produces no object observations.
/// VECTOR does not bundle trained CODM weights and does not claim a measured accuracy.
final class CoreMLEnemyDetector: TargetDetector, @unchecked Sendable {
    let identifier: String
    let isGameSpecificModel = false
    let usesAutomaticDetection: Bool
    let computeUnits: MLComputeUnits
    let modelDescriptor: CoreMLModelDescriptor?

    private let lock = NSLock()
    private var visionModel: VNCoreMLModel?
    private let trackingID = UUID()
    private(set) var lastObservationKind: String = "none"

    init(
        visionModel: VNCoreMLModel?,
        descriptor: CoreMLModelDescriptor?,
        identifier: String = "coreml-user-imported"
    ) {
        self.visionModel = visionModel
        self.modelDescriptor = descriptor
        self.identifier = identifier
        self.usesAutomaticDetection = visionModel != nil
        self.computeUnits = CoreMLComputePolicy.computeUnits
    }

    static func unavailable() -> CoreMLEnemyDetector {
        CoreMLEnemyDetector(visionModel: nil, descriptor: nil, identifier: "coreml-unavailable")
    }

    var isLoaded: Bool {
        lock.lock()
        defer { lock.unlock() }
        return visionModel != nil
    }

    func detect(in frame: PixelFrame) async -> [TargetDetection] {
        let model: VNCoreMLModel?
        lock.lock()
        model = visionModel
        lock.unlock()
        guard let model else { return [] }

        let request = VNCoreMLRequest(model: model)
        request.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(cvPixelBuffer: frame.buffer, options: [:])

        do {
            try handler.perform([request])
        } catch {
            lastObservationKind = "request-failed"
            return []
        }

        let observations = request.results ?? []
        if let objects = observations as? [VNRecognizedObjectObservation], !objects.isEmpty {
            lastObservationKind = "recognized-objects"
            return objects.compactMap { observation in
                detection(from: observation, frame: frame)
            }
        }

        if observations.contains(where: { $0 is VNClassificationObservation }) {
            lastObservationKind = "classification-only"
            return []
        }

        if observations.contains(where: { $0 is VNCoreMLFeatureValueObservation }) {
            lastObservationKind = "feature-values"
            return []
        }

        lastObservationKind = observations.isEmpty ? "empty" : "unsupported-output"
        return []
    }

    private func detection(from observation: VNRecognizedObjectObservation, frame: PixelFrame) -> TargetDetection? {
        let box = PixelRect.fromVisionNormalized(
            observation.boundingBox,
            imageWidth: Double(frame.width),
            imageHeight: Double(frame.height)
        ).clamped(toWidth: Double(frame.width), height: Double(frame.height))
        guard box.area >= 4 else { return nil }
        let confidence = Double(observation.confidence)
        return TargetDetection(
            boundingBox: box,
            center: box.center,
            confidence: confidence,
            trackingID: trackingID,
            timestamp: frame.timestamp
        )
    }
}
