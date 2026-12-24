import CoreVideo
import Foundation
import Vision

struct OpticalFlowEstimate: Equatable, Sendable {
    var medianDisplacement: PixelVector
    var confidence: Double
    var sampleCount: Int
    var method: String
}

/// Estimates dense or block-matched displacement, preferring static background after HUD masking.
final class OpticalFlowEngine: @unchecked Sendable {
    var mask: HUDMask?
    var stride: Int = 6

    private var previousBuffer: CVPixelBuffer?

    func reset() {
        previousBuffer = nil
    }

    func estimate(current frame: PixelFrame, reticle: PixelPoint?) -> OpticalFlowEstimate {
        defer { previousBuffer = PixelBufferCopy.copy(frame.buffer) ?? frame.buffer }

        guard let previousBuffer else {
            return OpticalFlowEstimate(medianDisplacement: .zero, confidence: 0, sampleCount: 0, method: "bootstrap")
        }

        #if targetEnvironment(simulator)
        // Vision optical flow has hung or stalled on some simulator runtimes.
        // Simulator analysis uses deterministic block matching instead.
        return blockMatch(from: previousBuffer, to: frame.buffer, reticle: reticle)
        #else
        if CVPixelBufferGetWidth(previousBuffer) == frame.width,
           CVPixelBufferGetHeight(previousBuffer) == frame.height,
           let vision = visionFlow(from: previousBuffer, to: frame.buffer, reticle: reticle) {
            return vision
        }

        return blockMatch(from: previousBuffer, to: frame.buffer, reticle: reticle)
        #endif
    }

    private func visionFlow(from previous: CVPixelBuffer, to current: CVPixelBuffer, reticle: PixelPoint?) -> OpticalFlowEstimate? {
        let request = VNGenerateOpticalFlowRequest(targetedCVPixelBuffer: current)
        request.computationAccuracy = .medium
        request.outputPixelFormat = kCVPixelFormatType_TwoComponent32Float
        let handler = VNImageRequestHandler(cvPixelBuffer: previous, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first as? VNPixelBufferObservation else { return nil }
            return summarizeFlowBuffer(observation.pixelBuffer, reticle: reticle, method: "vision-optical-flow")
        } catch {
            return nil
        }
    }

    private func summarizeFlowBuffer(_ buffer: CVPixelBuffer, reticle: PixelPoint?, method: String) -> OpticalFlowEstimate? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }

        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let mask = mask ?? HUDMask(imageWidth: Double(width), imageHeight: Double(height))

        var dxValues: [Double] = []
        var dyValues: [Double] = []
        dxValues.reserveCapacity((width / stride) * (height / stride))

        for y in Swift.stride(from: 0, to: height, by: stride) {
            for x in Swift.stride(from: 0, to: width, by: stride) {
                let point = PixelPoint(x: Double(x), y: Double(y))
                guard mask.isBackgroundCandidate(point, reticle: reticle) else { continue }
                let pointer = base.advanced(by: y * bytesPerRow + x * MemoryLayout<Float>.size * 2)
                    .assumingMemoryBound(to: Float.self)
                let dx = Double(pointer[0])
                let dy = Double(pointer[1])
                guard dx.isFinite, dy.isFinite, hypot(dx, dy) < 80 else { continue }
                dxValues.append(dx)
                dyValues.append(dy)
            }
        }

        return summarize(dxValues: dxValues, dyValues: dyValues, method: method)
    }

    func blockMatch(from previous: CVPixelBuffer, to current: CVPixelBuffer, reticle: PixelPoint?) -> OpticalFlowEstimate {
        guard let previousGray = grayscale(previous), let currentGray = grayscale(current) else {
            return OpticalFlowEstimate(medianDisplacement: .zero, confidence: 0, sampleCount: 0, method: "block-match-unavailable")
        }

        let width = previousGray.width
        let height = previousGray.height
        let mask = mask ?? HUDMask(imageWidth: Double(width), imageHeight: Double(height))
        let block = 8
        let search = 6

        var dxValues: [Double] = []
        var dyValues: [Double] = []

        var y = block
        while y < height - block {
            var x = block
            while x < width - block {
                let point = PixelPoint(x: Double(x), y: Double(y))
                if mask.isBackgroundCandidate(point, reticle: reticle) {
                    if let match = bestMatch(
                        previous: previousGray,
                        current: currentGray,
                        x: x,
                        y: y,
                        block: block,
                        search: search
                    ) {
                        dxValues.append(Double(match.dx))
                        dyValues.append(Double(match.dy))
                    }
                }
                x += max(stride, block)
            }
            y += max(stride, block)
        }

        return summarize(dxValues: dxValues, dyValues: dyValues, method: "block-match")
            ?? OpticalFlowEstimate(medianDisplacement: .zero, confidence: 0, sampleCount: 0, method: "block-match")
    }

    private func summarize(dxValues: [Double], dyValues: [Double], method: String) -> OpticalFlowEstimate? {
        guard dxValues.count >= 6, dxValues.count == dyValues.count else { return nil }
        let dx = median(dxValues)
        let dy = median(dyValues)
        let deviations = zip(dxValues, dyValues).map { hypot($0 - dx, $1 - dy) }
        let mad = median(deviations)
        let confidence = max(0, min(1, 1 - mad / 8))
        return OpticalFlowEstimate(
            medianDisplacement: PixelVector(dx: dx, dy: dy),
            confidence: confidence,
            sampleCount: dxValues.count,
            method: method
        )
    }

    private struct GrayImage {
        var width: Int
        var height: Int
        var pixels: [UInt8]
    }

    private func grayscale(_ buffer: CVPixelBuffer) -> GrayImage? {
        PixelBufferFactory.withReadableBGRA(buffer) { pixels, width, height, bytesPerRow in
            var gray = [UInt8](repeating: 0, count: width * height)
            for y in 0..<height {
                for x in 0..<width {
                    let offset = y * bytesPerRow + x * 4
                    let b = Double(pixels[offset])
                    let g = Double(pixels[offset + 1])
                    let r = Double(pixels[offset + 2])
                    gray[y * width + x] = UInt8(min(255, max(0, 0.2126 * r + 0.7152 * g + 0.0722 * b)))
                }
            }
            return GrayImage(width: width, height: height, pixels: gray)
        }
    }

    private func bestMatch(
        previous: GrayImage,
        current: GrayImage,
        x: Int,
        y: Int,
        block: Int,
        search: Int
    ) -> (dx: Int, dy: Int)? {
        var bestScore = Int.max
        var best = (dx: 0, dy: 0)
        for dy in -search...search {
            for dx in -search...search {
                let nx = x + dx
                let ny = y + dy
                guard nx >= 0, ny >= 0, nx + block < current.width, ny + block < current.height else { continue }
                var score = 0
                for by in 0..<block {
                    for bx in 0..<block {
                        let a = Int(previous.pixels[(y + by) * previous.width + (x + bx)])
                        let b = Int(current.pixels[(ny + by) * current.width + (nx + bx)])
                        score += abs(a - b)
                    }
                }
                if score < bestScore {
                    bestScore = score
                    best = (dx, dy)
                }
            }
        }
        return bestScore < block * block * 18 ? best : nil
    }

    private func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[mid - 1] + sorted[mid]) / 2
        }
        return sorted[mid]
    }
}
