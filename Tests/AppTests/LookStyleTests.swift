import XCTest
@testable import TouchbarCustomizations

final class LookStyleTests: XCTestCase {
    func testTextButtonIsBorderless() {
        let button = NSButton(title: "OK", target: nil, action: nil)
        LookStyle.textButton(button)
        XCTAssertFalse(button.isBordered)
    }

    func testTitleAndBodyUseTheLookColours() {
        let title = NSTextField(labelWithString: "T"), body = NSTextField(labelWithString: "B")
        LookStyle.title(title); LookStyle.body(body)
        XCTAssertEqual(title.textColor, Palette.nearWhite.nsColor)
        XCTAssertEqual(body.textColor, Palette.lavender.nsColor)
    }

    func testWindowIsDarkWithOutlineBackground() {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        LookStyle.window(window)
        XCTAssertEqual(window.appearance?.name, .darkAqua)
        XCTAssertEqual(window.backgroundColor, Palette.outline.nsColor)
    }

    func testSetTitleKeepsTheStyle() {
        let button = NSButton(title: "ADD", target: nil, action: nil)
        LookStyle.textButton(button)
        LookStyle.setTitle("REMOVE", on: button)
        XCTAssertEqual(button.title, "REMOVE")
        XCTAssertEqual(button.attributedTitle.string, "REMOVE")
        let attributes = button.attributedTitle.attributes(at: 0, effectiveRange: nil)
        XCTAssertTrue((attributes[.font] as? NSFont)?.fontName.contains("Silkscreen") == true)
        XCTAssertEqual(attributes[.foregroundColor] as? NSColor, Palette.lavender.nsColor)
        XCTAssertEqual(button.attributedAlternateTitle.string, "REMOVE")
    }
}
