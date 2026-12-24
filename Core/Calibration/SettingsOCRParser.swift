import CoreVideo
import Foundation
import Vision

struct OCRSensitivityHit: Equatable, Sendable {
    var key: String
    var label: String
    var value: Double
    var confidence: Float
}

/// Parses a settings screenshot with Vision OCR. Unrecognized fields stay untouched.
struct SettingsOCRParser: Sendable {
    private let aliases: [(key: String, label: String, tokens: [String])] = [
        ("camera", "Caméra", ["camera", "caméra", "sensibilite camera", "sensibilité caméra"]),
        ("firing", "Tir", ["firing", "fire", "tir", "sensibilite de tir"]),
        ("ads", "ADS", ["ads", "visée", "visee"]),
        ("redDot", "Point rouge", ["red dot", "point rouge", "reddot"]),
        ("holographic", "Holographique", ["holo", "holographic", "holographique"]),
        ("tactical", "Tactique", ["tactical", "tactique"]),
        ("scope2x", "2x", ["2x", "2.0x"]),
        ("scope3x", "3x", ["3x", "3.0x"]),
        ("scope4x", "4x", ["4x", "4.0x"]),
        ("scope6x", "6x", ["6x", "6.0x"]),
        ("scope8x", "8x", ["8x", "8.0x"]),
        ("sniper", "Sniper", ["sniper", "lunette"]),
        ("gyroscopeCamera", "Gyro caméra", ["gyro camera", "gyroscope camera", "gyro caméra"])
    ]

    func parse(pixelBuffer: CVPixelBuffer) async throws -> [OCRSensitivityHit] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:])
        try handler.perform([request])
        let observations = request.results ?? []
        let lines = observations.compactMap { observation -> (String, Float)? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return (candidate.string, candidate.confidence)
        }
        return parse(lines: lines)
    }

    func parse(lines: [(String, Float)]) -> [OCRSensitivityHit] {
        var hits: [OCRSensitivityHit] = []
        for (raw, confidence) in lines {
            let normalized = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            guard let value = firstNumber(in: raw) else { continue }
            if let alias = aliases.first(where: { alias in
                alias.tokens.contains(where: { normalized.contains($0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)) })
            }) {
                hits.append(OCRSensitivityHit(key: alias.key, label: alias.label, value: value, confidence: confidence))
            }
        }
        return hits
    }

    func apply(_ hits: [OCRSensitivityHit], to set: inout SensitivitySet) {
        for hit in hits {
            set.setValue(hit.value, for: hit.key)
        }
    }

    private func firstNumber(in text: String) -> Double? {
        let pattern = #"(\d+(?:[.,]\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range(at: 1), in: text)
        else { return nil }
        return Double(text[swiftRange].replacingOccurrences(of: ",", with: "."))
    }
}
