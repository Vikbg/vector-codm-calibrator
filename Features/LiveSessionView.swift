import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct LiveSessionView: View {
    @ObservedObject var session: SessionManager
    @State private var pickerItem: PhotosPickerItem?
    @State private var importerPresented = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    captureCard
                    telemetryCard
                    AimTrajectoryChart(
                        series: session.latestErrorSeries,
                        calibration: session.angularCalibration
                    )
                    AimDiagnosticsCard(
                        diagnostics: session.latestDiagnostics,
                        advice: session.latestAdvice,
                        progress: session.autoAnalysisProgress
                    )
                    importCard
                    privacyCard
                }
                .padding(20)
            }
            .background(VECTORTheme.background)
            .navigationTitle("Session live")
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await importPickedVideo(item) }
        }
        .fileImporter(isPresented: $importerPresented, allowedContentTypes: [.movie]) { result in
            if case let .success(url) = result {
                Task { await session.prepareImportedClip(from: url) }
            }
        }
        .sheet(isPresented: Binding(
            get: { session.pendingClip != nil },
            set: { if !$0 { session.cancelClipCalibration() } }
        )) {
            AutoClipAnalysisView(session: session)
        }
    }

    private var captureCard: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label(session.capture.state.title, systemImage: session.capture.state.isCapturing ? "record.circle" : "circle")
                        .font(.headline)
                    Spacer()
                    Circle()
                        .fill(session.capture.state.isCapturing ? .red : .gray)
                        .frame(width: 8, height: 8)
                }

                StatusBadge(text: "Validation iPhone requise", tone: VECTORTheme.warning)

                Text("Autorisez le partage de l’écran complet. VECTOR ne masque pas l’indicateur système, ne capture pas l’audio et ne conserve pas la vidéo.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Picker("Mode d’analyse", selection: $session.capture.samplingMode) {
                    ForEach(CaptureSamplingMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                .disabled(session.capture.state.isBusy)

                Picker("Exercice", selection: $session.selectedExercise) {
                    ForEach(ExerciseKind.allCases) { exercise in
                        Text(exercise.title).tag(exercise)
                    }
                }

                HStack {
                    if session.capture.state.isCapturing {
                        Button("Pause") { session.pauseSession() }
                            .buttonStyle(.bordered)
                        Button("Arrêter", role: .destructive) {
                            Task { await session.stopSession() }
                        }
                        .buttonStyle(.borderedProminent)
                    } else if session.capture.state.isPaused {
                        Button("Reprendre") {
                            Task { await session.resumeSession() }
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("Démarrer une session") {
                            Task { await session.startLiveSession() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                if let message = session.capture.state.statusMessage {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(VECTORTheme.warning)
                }
            }
        }
    }

    private var telemetryCard: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Télémétrie")
                    .font(.headline)
                HStack {
                    metric("Capturées", value: String(format: "%.1f i/s", session.capture.capturedFramesPerSecond))
                    metric("Analysées", value: String(format: "%.1f i/s", session.capture.analyzedFramesPerSecond))
                }
                HStack {
                    metric("Thermique", value: session.capture.telemetry.thermalStateTitle)
                    metric("Mémoire", value: String(format: "%.1f Mo", session.capture.telemetry.memoryFootprintMegabytes))
                }
                Text("Images reçues : \(session.capture.sampleCount)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var importCard: some View {
        VECTORCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Import vidéo · analyse automatique")
                    .font(.headline)
                Text("Importez un enregistrement d’entraînement ou de partie. VECTOR détecte ensuite les cibles, les LEDs et l’état de visée sans tap obligatoire.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                StatusBadge(text: session.detectorProvenance.uiLabel, tone: VECTORTheme.accent)
                PhotosPicker(selection: $pickerItem, matching: .videos) {
                    Label("Importer depuis Photos", systemImage: "film")
                }
                Button("Importer un fichier") { importerPresented = true }
                Text("Après l’import, « Analyser automatiquement » lance le pipeline. La revue manuelle reste disponible en option.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let summary = session.importSummary {
                    Text("Import : \(summary.analyzedSampleCount) images analysées en \(String(format: "%.2f", summary.duration)) s")
                        .font(.footnote)
                }
                if let error = session.lastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(VECTORTheme.warning)
                }
            }
        }
    }

    private var privacyCard: some View {
        VECTORCard {
            Label {
                Text("Aucune analytique. Aucune vidéo n’est conservée par défaut. L’arrêt de capture est immédiat.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: "lock.shield")
                    .foregroundStyle(VECTORTheme.good)
            }
        }
    }

    private func metric(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func importPickedVideo(_ item: PhotosPickerItem) async {
        do {
            guard let movie = try await item.loadTransferable(type: VideoFileTransfer.self) else { return }
            await session.prepareImportedClip(from: movie.url)
        } catch {
            session.lastError = error.localizedDescription
        }
    }
}

struct VideoFileTransfer: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let destination = FileManager.default.temporaryDirectory.appendingPathComponent("vector-import-\(UUID().uuidString).mov")
            try FileManager.default.copyItem(at: received.file, to: destination)
            return VideoFileTransfer(url: destination)
        }
    }
}
