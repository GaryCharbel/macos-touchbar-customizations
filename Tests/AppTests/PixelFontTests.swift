import XCTest
@testable import TouchbarCustomizations

final class PixelFontTests: XCTestCase {
    func testNSFontIsSilkscreen() {
        XCTAssertTrue(PixelFont.regular.nsFont(size: 16).fontName.contains("Silkscreen"))
        XCTAssertTrue(PixelFont.bold.nsFont(size: 16).fontName.contains("Silkscreen"))
    }
}
