import XCTest
@testable import TouchbarCustomizations

final class PixelImageViewTests: XCTestCase {
    private func makeImage(_ w: Int, _ h: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return ctx.makeImage()!
    }

    func testNearestNeighbourAndScale() {
        let view = PixelImageView()
        view.image = makeImage(30, 15)
        view.pointsPerPixel = 2
        XCTAssertEqual(view.intrinsicContentSize, NSSize(width: 60, height: 30))
        XCTAssertEqual(view.layer?.magnificationFilter, .nearest)
        XCTAssertEqual(view.layer?.minificationFilter, .nearest)
        XCTAssertEqual(view.layer?.contentsScale, 2)
        XCTAssertNotNil(view.layer?.contents)
    }

    func testNoImageHasNoSize() {
        XCTAssertEqual(PixelImageView().intrinsicContentSize, NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric))
    }
}
