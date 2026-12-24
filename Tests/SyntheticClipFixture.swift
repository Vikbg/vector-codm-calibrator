import Foundation
import XCTest

/// Pre-encoded 160×90 H.264 clip. Loading this file keeps simulator tests off
/// AVAssetWriter, whose first H.264 session can stall for more than a minute.
enum SyntheticClipFixture {
    static let width = 160
    static let height = 90
    static let resourceName = "vector-synth-clip"

    static func url(file: StaticString = #filePath, line: UInt = #line) throws -> URL {
        let bundle = Bundle(for: BundleToken.self)
        let url = bundle.url(forResource: resourceName, withExtension: "mp4")
            ?? bundle.url(forResource: resourceName, withExtension: "mp4", subdirectory: "Fixtures")
        guard let url else {
            XCTFail("Missing \(resourceName).mp4 in the VECTORTests bundle.", file: file, line: line)
            throw NSError(
                domain: "VECTORTests",
                code: 8,
                userInfo: [NSLocalizedDescriptionKey: "Missing \(resourceName).mp4 in the VECTORTests bundle."]
            )
        }
        return url
    }

    private final class BundleToken {}
}
