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
        ("camera", "Sensibilité de la caméra", ["sensibilite de la camera", "camera", "caméra", "sensibilite camera", "sensibilité caméra"]),
        ("firing", "Sensibilité du tir", ["sensibilite du tir", "firing", "fire", "tir", "sensibilite de tir"]),
        ("direction", "Sensibilité de direction", ["sensibilite de direction", "direction"]),
        ("ads", "Sensibilité visée", ["sensibilite visee", "ads", "visée", "visee"]),
        ("redDotHolographic", "Sensibilité point rouge/holographique", ["point rouge/holographique", "red dot", "point rouge", "reddot", "holo", "holographic", "holographique"]),
        ("tactical", "Sensibilité lunette tactique", ["lunette tactique", "tactical", "tactique"]),
        ("scope3x", "Lunette tactique X3", ["lunette tactique x3", "x3", "3x", "3.0x"]),
        ("scope4x", "Lunette tactique X4", ["lunette tactique x4", "x4", "4x", "4.0x"]),
        ("scope6x", "Lunette tactique X6", ["lunette tactique x6", "x6", "6x", "6.0x"]),
        ("scope8x", "Lunette tactique X8", ["lunette tactique x8", "x8", "8x", "8.0x"]),
        ("sniper", "Sensibilité lunette de tireur d’élite", ["tireur d'elite", "tireur d’elite", "sniper", "lunette de tireur"]),
        ("verticalRotation", "Sensibilité de rotation verticale", ["rotation verticale", "vertical"]),
        ("gyroscope", "Sensibilité du gyroscope", ["sensibilite du gyroscope", "gyro camera", "gyroscope camera", "gyro caméra", "gyroscope"])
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
