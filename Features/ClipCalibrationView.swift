import SwiftUI

struct ClipCalibrationView: View {
    @ObservedObject var session: SessionManager
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Touchez ou glissez sur l’image pour initialiser l’analyse. Cette graine alimente le pipeline existant ; elle n’invente aucune détection.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Picker("Mode", selection: $session.clipCalibrationMode) {
                    ForEach(ClipCalibrationMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if let clip = session.pendingClip {
                    GeometryReader { proxy in
                        ZStack {
                            Image(uiImage: clip.previewImage)
                                .resizable()
                                .scaledToFit()
                                .frame(width: proxy.size.width, height: proxy.size.height)
                            overlay(in: proxy.size, clip: clip)
                        }
                        .contentShape(Rectangle())
                        .gesture(dragGesture(viewSize: proxy.size, clip: clip))
                    }
                    .frame(maxHeight: 360)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    if let box = clip.targetBox {
                        Text(String(format: "Cible : x %.0f  y %.0f  %.0f×%.0f px", box.x, box.y, box.width, box.height))
                            .font(.footnote.monospacedDigit())
                    }
                    Text(String(format: "Offset réticule : %.0f, %.0f px", session.crosshairCalibration.offsetX, session.crosshairCalibration.offsetY))
                        .font(.footnote.monospacedDigit())
                }

                HStack {
                    Button("Annuler") {
                        session.cancelClipCalibration()
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                    Button("Analyser le clip") {
                        Task { await session.confirmClipCalibrationAndAnalyze() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
            .background(VECTORTheme.background)
            .navigationTitle("Calibration du clip")
        }
    }

    @ViewBuilder
    private func overlay(in viewSize: CGSize, clip: PendingClipCalibration) -> some View {
        let fitted = FrameCoordinateNormalizer.aspectFitRect(imageSize: clip.imageSize, in: viewSize)
        if let box = clip.targetBox {
            let rect = viewRect(for: box, fitted: fitted, imageSize: clip.imageSize)
            Rectangle()
                .stroke(VECTORTheme.accent, lineWidth: 2)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
        }
        if let tap = clip.crosshairTap {
            let point = viewPoint(for: tap, fitted: fitted, imageSize: clip.imageSize)
            Circle()
                .stroke(VECTORTheme.good, lineWidth: 2)
                .frame(width: 16, height: 16)
                .position(point)
        }
        if let start = dragStart, let current = dragCurrent, session.clipCalibrationMode == .targetBox {
            let rect = CGRect(
                x: min(start.x, current.x),
                y: min(start.y, current.y),
                width: abs(current.x - start.x),
                height: abs(current.y - start.y)
            )
            Rectangle()
                .stroke(VECTORTheme.warning, style: StrokeStyle(lineWidth: 1, dash: [4]))
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
        }
    }

    private func dragGesture(viewSize: CGSize, clip: PendingClipCalibration) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                dragStart = value.startLocation
                dragCurrent = value.location
            }
            .onEnded { value in
                defer {
                    dragStart = nil
                    dragCurrent = nil
                }
                switch session.clipCalibrationMode {
                case .targetBox:
                    if let rect = FrameCoordinateNormalizer.pixelRect(
                        start: value.startLocation,
                        end: value.location,
                        viewSize: viewSize,
                        imageSize: clip.imageSize
                    ) {
                        session.updatePendingTargetBox(rect)
                    }
                case .crosshair:
                    if let point = FrameCoordinateNormalizer.pixelPoint(
                        viewPoint: value.location,
                        viewSize: viewSize,
                        imageSize: clip.imageSize
                    ) {
                        session.updatePendingCrosshair(point)
                    }
                }
            }
    }

    private func viewRect(for box: PixelRect, fitted: CGRect, imageSize: CGSize) -> CGRect {
        CGRect(
            x: fitted.minX + CGFloat(box.x / Double(imageSize.width)) * fitted.width,
            y: fitted.minY + CGFloat(box.y / Double(imageSize.height)) * fitted.height,
            width: CGFloat(box.width / Double(imageSize.width)) * fitted.width,
            height: CGFloat(box.height / Double(imageSize.height)) * fitted.height
        )
    }

    private func viewPoint(for point: PixelPoint, fitted: CGRect, imageSize: CGSize) -> CGPoint {
        CGPoint(
            x: fitted.minX + CGFloat(point.x / Double(imageSize.width)) * fitted.width,
            y: fitted.minY + CGFloat(point.y / Double(imageSize.height)) * fitted.height
        )
    }
}
