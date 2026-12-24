import CoreGraphics
import XCTest
@testable import VECTOR

final class FrameCoordinateNormalizerTests: XCTestCase {
    func testAspectFitLetterboxesWideView() {
        let fitted = FrameCoordinateNormalizer.aspectFitRect(
            imageSize: CGSize(width: 160, height: 90),
            in: CGSize(width: 320, height: 320)
        )
        XCTAssertEqual(fitted.width, 320, accuracy: 0.001)
        XCTAssertEqual(fitted.height, 180, accuracy: 0.001)
        XCTAssertEqual(fitted.minX, 0, accuracy: 0.001)
        XCTAssertEqual(fitted.minY, 70, accuracy: 0.001)
    }

    func testTapAtFittedCenterMapsToImageCenter() {
        let viewSize = CGSize(width: 320, height: 320)
        let imageSize = CGSize(width: 160, height: 90)
        let fitted = FrameCoordinateNormalizer.aspectFitRect(imageSize: imageSize, in: viewSize)
        let tap = CGPoint(x: fitted.midX, y: fitted.midY)
        let pixel = FrameCoordinateNormalizer.pixelPoint(viewPoint: tap, viewSize: viewSize, imageSize: imageSize)
        XCTAssertEqual(pixel?.x ?? -1, 80, accuracy: 0.001)
        XCTAssertEqual(pixel?.y ?? -1, 45, accuracy: 0.001)
    }

    func testDragOutsidePreviewClampsToImageBounds() {
        let viewSize = CGSize(width: 200, height: 200)
        let imageSize = CGSize(width: 100, height: 50)
        let rect = FrameCoordinateNormalizer.pixelRect(
            start: CGPoint(x: -20, y: -20),
            end: CGPoint(x: 400, y: 400),
            viewSize: viewSize,
            imageSize: imageSize
        )
        XCTAssertEqual(rect?.x ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(rect?.y ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(rect?.width ?? 0, 100, accuracy: 0.5)
        XCTAssertEqual(rect?.height ?? 0, 50, accuracy: 0.5)
    }

    func testNormalizedCoordinatesStayInsideUnitSquare() {
        let normalized = FrameCoordinateNormalizer.normalized(
            PixelPoint(x: 40, y: 30),
            imageSize: CGSize(width: 160, height: 90)
        )
        XCTAssertEqual(normalized.x, 0.25, accuracy: 0.0001)
        XCTAssertEqual(normalized.y, 30.0 / 90.0, accuracy: 0.0001)
    }

    func testCrosshairOffsetIsRelativeToImageCenter() {
        let offset = FrameCoordinateNormalizer.crosshairOffset(
            tap: PixelPoint(x: 90, y: 40),
            imageWidth: 160,
            imageHeight: 90
        )
        XCTAssertEqual(offset.offsetX, 10, accuracy: 0.0001)
        XCTAssertEqual(offset.offsetY, -5, accuracy: 0.0001)
    }
}
