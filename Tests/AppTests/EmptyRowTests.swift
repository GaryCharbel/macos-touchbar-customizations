//
//  EmptyRowTests.swift
//  AppTests
//
//  The empty row in the pixel look: the awake buddy, a message and a text button on black.
//  The test host has no Touch Bar, so nothing is presented.
//

import XCTest
@testable import TouchbarCustomizations

final class EmptyRowTests: XCTestCase {

	static func allViews(of controller: EmptyTouchBarController) -> [NSView] {
		guard let bar = controller.touchBar else { return [] }
		let roots = bar.templateItems.compactMap { ($0 as? NSCustomTouchBarItem)?.view }
		return roots + roots.flatMap { $0.recursiveSubviews }
	}

	private func load() -> (EmptyTouchBarController, [NSView]) {
		let controller: EmptyTouchBarController = EmptyTouchBarController.load()
		return (controller, Self.allViews(of: controller))
	}

	func testBuddyAndNoBezel() throws {
		let (_, views) = load()
		XCTAssertTrue(views.compactMap { $0 as? NSImageView }.allSatisfy { $0.image?.name() != "widget-icon" }, "the Pock cube is gone")
		let buddies = views.compactMap { $0 as? PixelImageView }
		XCTAssertEqual(buddies.count, 1)
		let buddy = try XCTUnwrap(buddies.first)
		let image = try XCTUnwrap(buddy.image)
		XCTAssertEqual(image.width, 48)
		XCTAssertEqual(image.height, 30)
		XCTAssertEqual(buddy.pointsPerPixel, 1)
		XCTAssertEqual(buddy.intrinsicContentSize, NSSize(width: 48, height: 30))
		XCTAssertEqual(buddy.layer?.magnificationFilter, .nearest)
		XCTAssertEqual(buddy.accessibilityLabel(), "Buddy")
		let buttons = views.compactMap { $0 as? NSButton }
		XCTAssertFalse(buttons.isEmpty)
		for button in buttons {
			XCTAssertFalse(button.isBordered)
		}
	}

	/// The text is PixelText at 2 pt per font pixel (a 16 pt face), so it is drawn on whole
	/// points and never antialiased by AppKit.
	func testTextIsPixelTextOnWholePoints() throws {
		let (_, views) = load()
		let message = try XCTUnwrap(views.compactMap { $0 as? NSImageView }.first { $0.accessibilityLabel() == "No widgets on the row" })
		let expected = PixelText.mask("NO WIDGETS ON THE ROW", font: .regular)
		let image = try XCTUnwrap(message.image)
		XCTAssertEqual(image.size, NSSize(width: expected.width * 2, height: 10))
		XCTAssertEqual(message.imageScaling, .scaleNone)
		let button = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first)
		let title = PixelText.mask("CUSTOMIZE ›", font: .regular)
		XCTAssertEqual(button.imagePosition, .imageOnly)
		XCTAssertEqual(button.image?.size, NSSize(width: title.width * 2, height: 10))
		XCTAssertEqual(button.alternateImage?.size, button.image?.size)
		func firstPixel(_ image: NSImage?) -> [UInt8]? {
			guard let rep = image?.representations.first as? NSBitmapImageRep else { return nil }
			for y in 0..<rep.pixelsHigh { for x in 0..<rep.pixelsWide {
				var p = [Int](repeating: 0, count: 4)
				rep.getPixel(&p, atX: x, y: y)
				if p[3] > 0 { return p.map { UInt8($0) } }
			} }
			return nil
		}
		XCTAssertEqual(firstPixel(button.image)?.prefix(3).map { $0 }, [0xbb, 0xaa, 0xf5])
		XCTAssertEqual(firstPixel(button.alternateImage)?.prefix(3).map { $0 }, [0xf4, 0xf0, 0xff], "near-white while pressed")
	}

	func testActionButtonKeepsTagAndAction() throws {
		let (controller, views) = load()
		let button = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first)
		XCTAssertEqual(button.tag, 1)
		XCTAssertEqual(button.action, NSSelectorFromString("actionButtonPressed:"))
		XCTAssertTrue(button.target === controller)
	}

	func testCustomizeButtonAsksForTheRowPalette() throws {
		let (controller, views) = load()
		let button = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first)
		var asked = 0
		controller.onCustomize = { asked += 1 }
		controller.isVisible = true
		controller.perform(NSSelectorFromString("actionButtonPressed:"), with: button)
		XCTAssertEqual(asked, 1)
	}

	func testCopy() throws {
		let (_, views) = load()
		let button = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first)
		let message = try XCTUnwrap(views.compactMap { $0 as? NSImageView }.first)
		XCTAssertEqual(message.accessibilityLabel(), "No widgets on the row")
		XCTAssertEqual(button.title, "CUSTOMIZE ›")
		XCTAssertEqual(button.accessibilityLabel(), "Customize row")
	}
}
