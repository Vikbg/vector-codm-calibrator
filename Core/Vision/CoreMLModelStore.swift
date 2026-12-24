import Foundation
import UniformTypeIdentifiers

/// Copies a user-imported Core ML package into Application Support. No network transfer.
actor CoreMLModelStore {
    private let directory: URL
    private let fileManager: FileManager

    init(directory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let directory {
            self.directory = directory
        } else {
            let root = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                .appendingPathComponent("VECTOR", isDirectory: true)
                .appendingPathComponent("Models", isDirectory: true)
            self.directory = root
        }
        try? fileManager.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    nonisolated static var importableTypes: [UTType] {
        var types: [UTType] = [.folder, .package, .data]
        for ext in ["mlmodelc", "mlpackage", "mlmodel"] {
            if let type = UTType(filenameExtension: ext) {
                types.append(type)
            }
        }
        return types
    }

    func installedModelURL() -> URL? {
        let contents = (try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []
        return contents.first { CoreMLModelLoader.supportedExtensions.contains($0.pathExtension.lowercased()) }
    }

    func descriptor() -> CoreMLModelDescriptor? {
        guard let url = installedModelURL() else { return nil }
        return CoreMLModelDescriptor(
            fileName: url.lastPathComponent,
            format: url.pathExtension.lowercased(),
            compiledPath: url.path,
            loadedAt: (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        )
    }

    func importModel(from source: URL) async throws -> CoreMLModelDescriptor {
        let accessed = source.startAccessingSecurityScopedResource()
        defer {
            if accessed { source.stopAccessingSecurityScopedResource() }
        }

        let ext = source.pathExtension.lowercased()
        guard CoreMLModelLoader.supportedExtensions.contains(ext) else {
            throw CoreMLLoadError.unsupportedFormat(ext.isEmpty ? source.lastPathComponent : ext)
        }

        try wipeInstalledModels()
        let destination = directory.appendingPathComponent("imported.\(ext)")
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.copyItem(at: source, to: destination)

        // Validate by actually loading. A copied file that cannot be opened is removed.
        do {
            _ = try await CoreMLModelLoader.loadModel(from: destination)
        } catch {
            try? fileManager.removeItem(at: destination)
            throw error
        }

        return CoreMLModelDescriptor(
            fileName: destination.lastPathComponent,
            format: ext,
            compiledPath: destination.path,
            loadedAt: Date()
        )
    }

    func makeDetector() async -> any TargetDetector {
        guard let url = installedModelURL() else {
            return UnavailableCoreMLDetector()
        }
        do {
            let model = try await CoreMLModelLoader.loadModel(from: url)
            let vision = try CoreMLModelLoader.makeVisionModel(from: model)
            return CoreMLEnemyDetector(
                visionModel: vision,
                descriptor: descriptor(),
                identifier: "coreml-user-imported"
            )
        } catch {
            return UnavailableCoreMLDetector()
        }
    }

    func wipeInstalledModels() throws {
        guard fileManager.fileExists(atPath: directory.path) else { return }
        let contents = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for url in contents {
            try fileManager.removeItem(at: url)
        }
    }
}
