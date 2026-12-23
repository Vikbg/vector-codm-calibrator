import XCTest
@testable import VECTOR

final class CaptureQualityTests: XCTestCase {
    func testEstimatesRecentFrameRate() {
        var quality = CaptureQuality()
        for index in 0...30 {
            quality.recordSample(at: Double(index) / 30)
        }

        XCTAssertEqual(quality.sampleCount, 31)
        XCTAssertEqual(quality.estimatedFramesPerSecond, 30, accuracy: 0.001)
    }

    func testDropsNonFiniteAndNonMonotonicTimestamps() {
        var quality = CaptureQuality()
        quality.recordSample(at: 1)
        quality.recordSample(at: 1)
        quality.recordSample(at: 0.5)
        quality.recordSample(at: .infinity)
        quality.recordSample(at: 1.5)

        XCTAssertEqual(quality.sampleCount, 2)
        XCTAssertEqual(quality.estimatedFramesPerSecond, 2, accuracy: 0.001)
    }

    func testRecentWindowDoesNotRetainOldSamples() {
        var quality = CaptureQuality()
        quality.recordSample(at: 0)
        quality.recordSample(at: 0.5)
        quality.recordSample(at: 2)

        XCTAssertEqual(quality.sampleCount, 3)
        XCTAssertEqual(quality.estimatedFramesPerSecond, 0)
    }

    func testRetainedTimestampWindowIsBoundedAtHighRates() {
        var quality = CaptureQuality()
        for index in 0..<2_000 {
            quality.recordSample(at: Double(index) / 1_000)
        }

        XCTAssertEqual(quality.sampleCount, 2_000)
        XCTAssertEqual(quality.estimatedFramesPerSecond, 1_000, accuracy: 0.001)
    }
}
