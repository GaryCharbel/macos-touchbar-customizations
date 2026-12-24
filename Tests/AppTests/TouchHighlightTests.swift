//
//  TouchHighlightTests.swift
//  Touchbar Customizations
//
//  On the Touch Bar, AppKit tracks a button's touch on its cell: `-[NSControl touchesBegan…]`,
//  `touchesMoved…` (finger off / back on), `_touchEnded:` and `_touchCancelled:` call only
//  `cell.highlight(_:withFrame:in:)`, never the control's `isHighlighted` setter. These tests
//  drive that exact call, so the pressed look must follow the cell, not the view property.
//

import XCTest
@testable import TouchbarCustomizations

final class TouchHighlightTests: XCTestCase {

	/// What AppKit does on touch-down (flag true) and on lift, cancel or drag-off (flag false).
	private func touch(_ button: NSButton, down: Bool) throws {
		let cell = try XCTUnwrap(button.cell)
		cell.highlight(down, withFrame: button.bounds, in: button)
	}

	func testLauncherIconDimsWhileTouched() throws {
		let app = LauncherApp(bundleIdentifier: "com.apple.finder", name: "Finder", url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
		let button = LauncherButton(app: app, icon: NSImage(size: NSSize(width: 28, height: 28)))
		try touch(button, down: true)
		XCTAssertEqual(button.iconView.alphaValue, 0.6, accuracy: 0.001)
		try touch(button, down: false)
		XCTAssertEqual(button.iconView.alphaValue, 1)
	}

	/// The screen-edge mouse path sets the control's property: it still dims.
	func testLauncherIconDimsOnMouseHighlight() {
		let app = LauncherApp(bundleIdentifier: "com.apple.finder", name: "Finder", url: nil)
		let button = LauncherButton(app: app, icon: NSImage(size: NSSize(width: 28, height: 28)))
		button.isHighlighted = true
		XCTAssertEqual(button.iconView.alphaValue, 0.6, accuracy: 0.001)
		button.isHighlighted = false
		XCTAssertEqual(button.iconView.alphaValue, 1)
	}

	func testDiscordIconDimsWhileTouchedAndBadgeStays() throws {
		let button = DiscordIconButton()
		try touch(button, down: true)
		XCTAssertEqual(button.iconView.alphaValue, 0.6, accuracy: 0.001)
		XCTAssertEqual(button.badgeView.alphaValue, 1)
		try touch(button, down: false)
		XCTAssertEqual(button.iconView.alphaValue, 1)
	}

	func testNowPlayingGlyphSwapsColourWhileTouched() throws {
		let button = NowPlayingGlyphButton(glyph: NowPlayingGlyphs.next, color: Palette.lavender,
										   pressedColor: Palette.nearWhite, label: "Next")
		let idle = NowPlayingGlyphs.image(NowPlayingGlyphs.next, color: Palette.lavender).tiffRepresentation
		let pressed = NowPlayingGlyphs.image(NowPlayingGlyphs.next, color: Palette.nearWhite).tiffRepresentation
		XCTAssertEqual(button.glyphView.image?.tiffRepresentation, idle)
		try touch(button, down: true)
		XCTAssertEqual(button.glyphView.image?.tiffRepresentation, pressed)
		try touch(button, down: false)
		XCTAssertEqual(button.glyphView.image?.tiffRepresentation, idle)
	}

	/// Lift inside still sends the action: the cell swap keeps NSButton's own tracking.
	func testLauncherButtonStillSendsItsAction() {
		final class Target: NSObject {
			var hits = 0
			@objc func hit(_ sender: Any?) { hits += 1 }
		}
		let target = Target()
		let app = LauncherApp(bundleIdentifier: "com.apple.finder", name: "Finder", url: nil)
		let button = LauncherButton(app: app, icon: NSImage(size: NSSize(width: 28, height: 28)))
		button.target = target
		button.action = #selector(Target.hit(_:))
		button.performClick(nil)
		XCTAssertEqual(target.hits, 1)
	}

}
