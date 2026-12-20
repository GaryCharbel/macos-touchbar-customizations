import XCTest
@testable import TouchbarCustomizations

final class PaletteTests: XCTestCase {
    func testValuesMatchTheBuddySheet() {
        XCTAssertEqual(Palette.outline.rgb, 0x140a2a)
        XCTAssertEqual(Palette.hood.rgb, 0x5a3fb0)
        XCTAssertEqual(Palette.hoodShade.rgb, 0x3a2780)
        XCTAssertEqual(Palette.face.rgb, 0xb7a3ff)
        XCTAssertEqual(Palette.faceShade.rgb, 0x8c76e6)
        XCTAssertEqual(Palette.crown.rgb, 0xe8b23e)
        XCTAssertEqual(Palette.crownShade.rgb, 0xa8741f)
        XCTAssertEqual(Palette.gem.rgb, 0x2fd37f)
        XCTAssertEqual(Palette.red.rgb, 0xff2e3a)
        XCTAssertEqual(Palette.glow.rgb, 0xff8a93)
        XCTAssertEqual(Palette.eyeHighlight.rgb, 0xffe3e6)
        XCTAssertEqual(Palette.nearWhite.rgb, 0xf4f0ff)
        XCTAssertEqual(Palette.mouth.rgb, 0x2a0c26)
        XCTAssertEqual(Palette.tongue.rgb, 0xe07a9a)
        XCTAssertEqual(Palette.lavender.rgb, 0xbbaaf5)
    }

    func testCoverRampHasSixEntriesAndNoRed() {
        XCTAssertEqual(Palette.coverRamp.count, 6)
        XCTAssertEqual(Palette.coverRamp, [Palette.outline, Palette.hoodShade, Palette.hood,
                                           Palette.faceShade, Palette.face, Palette.nearWhite])
        XCTAssertFalse(Palette.coverRamp.contains(Palette.red))
        XCTAssertFalse(Palette.coverRamp.contains(Palette.glow))
    }

    func testColoursConvertToSRGB() {
        let c = Palette.nearWhite.nsColor.usingColorSpace(.sRGB)!
        XCTAssertEqual(Int((c.redComponent * 255).rounded()), 0xf4)
        XCTAssertEqual(Int((c.greenComponent * 255).rounded()), 0xf0)
        XCTAssertEqual(Int((c.blueComponent * 255).rounded()), 0xff)
        XCTAssertEqual(Palette.nearWhite.cgColor.alpha, 1)
    }
}
