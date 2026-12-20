//
//  DebugConsoleTests.swift
//  AppTests
//
//  The debug console window in the pixel look, with the three actions that used to live
//  in the Debug... submenu. Nothing is clicked or shown.
//

import XCTest
@testable import TouchbarCustomizations

final class DebugConsoleTests: XCTestCase {

	private func loaded() -> (DebugConsoleViewController, [NSView]) {
		let controller = DebugConsoleViewController()
		let root: NSView = controller.view
		return (controller, [root] + root.recursiveSubviews)
	}

	func testMovedDebugActionsAreInTheConsole() {
		let (_, views) = loaded()
		let actions = Set(views.compactMap { ($0 as? NSButton)?.action }.map(NSStringFromSelector))
		for name in ["reloadWidgets", "toggleTouchBarVisibility", "relaunch"] {
			XCTAssertTrue(actions.contains(name), "no console button for \(name)")
		}
	}

	func testConsoleUsesTheLook() throws {
		let (controller, views) = loaded()
		XCTAssertTrue(views.compactMap { $0 as? NSBox }.isEmpty, "no boxes, no separators")
		XCTAssertEqual(controller.titleLabel.font?.familyName, "Silkscreen")
		XCTAssertEqual(controller.titleLabel.textColor, Palette.nearWhite.nsColor)
		for button in views.compactMap({ $0 as? NSButton }) where button.action != nil {
			XCTAssertFalse(button.accessibilityLabel()?.isEmpty ?? true, button.title)
			if button.imagePosition == .imageOnly {
				// The one pixel-glyph button: the clear-filter cross.
				XCTAssertNotNil(button.image, "an icon-only control draws its pixel glyph")
				continue
			}
			XCTAssertFalse(button.attributedTitle.string.isEmpty, "every control shows a title")
			let font = button.attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
			XCTAssertEqual(font?.familyName, "Silkscreen", button.title)
		}
	}

	func testLoadingTheConsoleDoesNotRedirectOutput() {
		var first = stat(), second = stat()
		fstat(STDOUT_FILENO, &first)
		_ = DebugConsoleViewController().view
		fstat(STDOUT_FILENO, &second)
		XCTAssertEqual(first.st_ino, second.st_ino, "viewDidLoad must not capture stdout")
	}

	// MARK: Pixel look (console art)

	func testShowOnLaunchIsAPixelSwitch() throws {
		_ = makeIsolatedDefaults(for: self)
		Preferences[.showDebugConsoleOnLaunch] = true
		// Not viewWillAppear: that captures stdout, which would cut off the test run's output.
		let (_, views) = loaded()
		let toggle = try XCTUnwrap(views.compactMap { $0 as? PixelSwitch }.first)
		XCTAssertEqual(toggle.accessibilityLabel(), "Show on launch")
		XCTAssertTrue(toggle.isOn)
		XCTAssertFalse(views.contains { ($0 as? NSButton)?.title == "Show on launch" && !$0.isHidden },
					   "the system checkbox is gone")
		let label = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first { $0.attributedTitle.string == "SHOW ON LAUNCH" })
		XCTAssertEqual(label.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor,
					   Palette.nearWhite.nsColor)
		XCTAssertEqual((label.attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize, 16)
		label.performClick(nil)
		XCTAssertFalse(toggle.isOn, "clicking the label toggles the switch")
		XCTAssertFalse(Preferences[.showDebugConsoleOnLaunch])
	}

	func testFilterHasThePixelMagnifierAndCross() throws {
		let (_, views) = loaded()
		let glyph = try XCTUnwrap(views.compactMap { $0 as? PixelMaskView }.first { $0.mask == .magnifier })
		XCTAssertEqual(glyph.intrinsicContentSize, NSSize(width: 14, height: 14))
		XCTAssertEqual(glyph.color, Palette.lavender)
		XCTAssertFalse(glyph.superview?.subviews.contains { $0 is NSImageView && !$0.isHidden } ?? true,
					   "the system filter icon is hidden")
		let clear = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first { $0.accessibilityLabel() == "Clear filter" })
		XCTAssertEqual(clear.imagePosition, .imageOnly)
		XCTAssertEqual(clear.image?.size, NSSize(width: 10, height: 10))
	}

	func testConsoleWindowDrawsItsOwnTitle() {
		let controller = DebugConsoleViewController()
		let window = AppController.shared.makeDebugConsoleWindow(for: controller)
		XCTAssertEqual(window.titleVisibility, .hidden)
		XCTAssertTrue(window.titlebarAppearsTransparent)
		XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
		XCTAssertEqual(window.title, "Touchbar Customizations • Debug Console")
		XCTAssertFalse(window.isVisible)
		window.layoutIfNeeded()
		let titleTop = controller.titleLabel.convert(controller.titleLabel.bounds, to: nil).maxY
		let contentTop = window.contentView?.bounds.maxY ?? 0
		XCTAssertGreaterThanOrEqual(contentTop - titleTop, 28, "the title clears the traffic lights")
		// Released on close in the app; under ARC here, so keep it alive through close.
		window.isReleasedWhenClosed = false
		window.close()
	}
}
