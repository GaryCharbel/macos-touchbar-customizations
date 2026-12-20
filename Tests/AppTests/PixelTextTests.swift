import XCTest
@testable import TouchbarCustomizations

final class PixelTextTests: XCTestCase {
    func testFontsLoadFromBundle() {
        XCTAssertNotNil(PixelFont.regular.cgFont)
        XCTAssertNotNil(PixelFont.bold.cgFont)
    }

    func testMaskIsFiveRowsTall() {
        XCTAssertEqual(PixelText.mask("ESC", font: .regular).height, 5)
    }

    /// Opt-in descender row: "Q" keeps its tail; the default mask is the same 5 rows.
    func testDescenderRowKeepsTheQTail() {
        let plain = PixelText.mask("Q", font: .regular)
        let tall = PixelText.mask("Q", font: .regular, descenderRows: PixelText.descenderRows)
        XCTAssertEqual(PixelText.descenderRows, 1)
        XCTAssertEqual(plain.height, 5)
        XCTAssertEqual(tall.height, 6)
        XCTAssertEqual(tall.width, plain.width)
        XCTAssertEqual(Array(tall.bits.prefix(plain.width * 5)), plain.bits, "cap rows unchanged")
        XCTAssertTrue(tall.bits[5 * tall.width + 4], "tail pixel at x=4 in the row under the baseline")
        XCTAssertEqual(PixelText.mask("Q", font: .regular, descenderRows: 0), plain)
    }

    func testUnderscoreIsVisibleOnlyWithTheDescenderRow() {
        XCTAssertFalse(PixelText.mask("_", font: .regular).bits.contains(true))
        let tall = PixelText.mask("_", font: .regular, descenderRows: 1)
        XCTAssertTrue(tall.bits.suffix(tall.width).contains(true))
        let comma = PixelText.mask("A,", font: .regular, descenderRows: 1)
        XCTAssertTrue(comma.bits.suffix(comma.width).contains(true), "the comma's tail")
    }

    /// Callers that don't opt in get exactly what they had: clock digits, Esc, ALLOW, tabs.
    func testOtherCallersAreUnchanged() {
        for text in ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", ":"] {
            XCTAssertEqual(PixelText.mask(text, font: .bold), PixelText.mask(text, font: .bold, descenderRows: 0), text)
            XCTAssertEqual(PixelText.mask(text, font: .bold).height, 5, text)
        }
        for text in ["ESC", "ALLOW", "+ APPS", "GENERAL"] {
            XCTAssertEqual(PixelText.image(text, font: .regular, pointsPerPixel: 2, color: Palette.lavender).size.height, 10, text)
        }
        XCTAssertEqual(PixelText.image("QUEEN", font: .regular, pointsPerPixel: 2, color: Palette.lavender,
                                       descenderRows: 1).size.height, 12)
    }

    func testMaskMatchesReference() {
        // Captured from render3.swift's textMask (Silkscreen Bold, CTFont size 8).
        let rows = ["..###.",
                    ".##.##",
                    ".##.##",
                    ".##.##",
                    "..###."]
        let expected = PixelMask(width: 6, height: 5,
                                 bits: rows.flatMap { $0.map { $0 == "#" } })
        XCTAssertEqual(PixelText.mask("0", font: .bold), expected)
    }

    func testImageHasOnlyOneColourAndTransparency() throws {
        let image = PixelText.image("20:28", font: .bold, pointsPerPixel: 3, color: Palette.nearWhite)
        let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = try XCTUnwrap(CGContext(data: &data, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var opaque = 0
        for i in stride(from: 0, to: data.count, by: 4) {
            if data[i + 3] == 0 { continue }
            opaque += 1
            XCTAssertEqual(data[i + 3], 255)
            XCTAssertEqual(data[i], 0xf4)
            XCTAssertEqual(data[i + 1], 0xf0)
            XCTAssertEqual(data[i + 2], 0xff)
        }
        XCTAssertGreaterThan(opaque, 0)
    }

    func testImageSizeIsWholePoints() {
        let image = PixelText.image("20:28", font: .bold, pointsPerPixel: 3, color: Palette.nearWhite)
        XCTAssertEqual(image.size.width, CGFloat(PixelText.width("20:28", font: .bold, pointsPerPixel: 3)))
        XCTAssertEqual(image.size.height, 15)
        let rep = image.representations.first as? NSBitmapImageRep
        XCTAssertEqual(rep?.pixelsWide, Int(image.size.width) * 2)
        XCTAssertEqual(rep?.pixelsHigh, 30)
    }

    func testNSFontRejectsOffGridSizes() {
        XCTAssertTrue(PixelFont.isOnGrid(8))
        XCTAssertTrue(PixelFont.isOnGrid(16))
        XCTAssertTrue(PixelFont.isOnGrid(24))
        XCTAssertFalse(PixelFont.isOnGrid(12))
        XCTAssertFalse(PixelFont.isOnGrid(13))
    }
}
