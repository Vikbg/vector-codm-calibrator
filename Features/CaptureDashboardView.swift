import SwiftUI

struct CaptureDashboardView: View {
    @StateObject private var capture = ScreenCaptureEngine()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    captureCard
                    qualityCard
                    privacyNote
                }
                .padding(20)
            }
            .background(Color(red: 0.035, green: 0.047, blue: 0.071))
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("VECTOR")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .tracking(3)
                .foregroundStyle(.cyan)
            Text("Laboratoire de sensibilité")
                .font(.system(size: 30, weight: .semibold, design: .rounded))
            Text("Prototype de capture · Phase 1")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 24)
    }

    private var captureCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label(capture.state.title, systemImage: capture.state.isCapturing ? "record.circle" : "circle")
                    .font(.headline)
                Spacer()
                Circle()
                    .fill(capture.state.isCapturing ? .red : .gray)
                    .frame(width: 8, height: 8)
            }

            Text("Autorisez le partage de l’écran complet dans le panneau système. VECTOR ne stocke pas la vidéo et ne capture pas l’audio.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Picker("Cadence maximale demandée", selection: $capture.samplingMode) {
                ForEach(CaptureSamplingMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .disabled(capture.state.isBusy)

            if capture.state.isCapturing {
                Button(role: .destructive, action: capture.stopCapture) {
                    Label("Arrêter la session", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button(action: capture.requestCapture) {
                    Label("Démarrer la capture", systemImage: "record.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(capture.state == .requestingPermission || capture.state == .starting || capture.state == .stopping)
            }

            if case let .failed(message) = capture.state {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
    }

    private var qualityCard: some View {
        HStack(spacing: 0) {
            metric(value: "\(capture.sampleCount)", label: "Images reçues")
            Divider().overlay(.white.opacity(0.15)).frame(height: 44)
            metric(value: String(format: "%.1f", capture.capturedFramesPerSecond), label: "i/s observées")
        }
        .padding(20)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
    }

    private func metric(value: String, label: String) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(size: 25, weight: .semibold, design: .rounded).monospacedDigit())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var privacyNote: some View {
        Label {
            Text("Analyse locale uniquement. Les échantillons d’image sont libérés dès leur réception; aucun enregistrement vidéo n’est conservé.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: "lock.shield")
                .foregroundStyle(.green)
        }
        .padding(.horizontal, 4)
    }
}
