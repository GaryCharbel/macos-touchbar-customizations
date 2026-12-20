//
//  EmptyTouchBarLayoutTests.swift
//  AppTests
//

import XCTest
@testable import TouchbarCustomizations

final class EmptyTouchBarLayoutTests: XCTestCase {

	/// The empty-row message and button must never be clipped: each is at least as wide as
	/// its text needs, and the whole item fits the 1085 pt Touch Bar.
	func testEmptyRowLabelsAreNotClipped() throws {
		let controller: EmptyTouchBarController = EmptyTouchBarController.load()
		let views = EmptyRowTests.allViews(of: controller)
		let message = try XCTUnwrap(views.compactMap { $0 as? NSImageView }.first)
		let button = try XCTUnwrap(views.compactMap { $0 as? NSButton }.first)
		let buddy = try XCTUnwrap(views.compactMap { $0 as? PixelImageView }.first)
		XCTAssertEqual(message.accessibilityLabel(), "No widgets on the row")
		XCTAssertEqual(button.title, "CUSTOMIZE ›")

		var root: NSView = message
		while let parent = root.superview { root = parent }
		root.layoutSubtreeIfNeeded()
		let controls: [NSView] = [message, button]
		for control in controls {
			// Each touch bar item has its own view tree.
			root = control
			while let parent = root.superview { root = parent }
			root.layoutSubtreeIfNeeded()
			XCTAssertGreaterThan(control.frame.width, 0)
			XCTAssertGreaterThanOrEqual(control.frame.width + 0.5, control.intrinsicContentSize.width, "\(control) is clipped")
			XCTAssertGreaterThanOrEqual(control.frame.height + 0.5, 10, "\(control) is clipped")
			XCTAssertLessThanOrEqual(control.frame.height, 30.5, "\(control)")
			// The 10 pt text sits centred in the 30 pt item, so its top is a whole point (10).
			XCTAssertEqual(((control.frame.height - 10) / 2).rounded(), (control.frame.height - 10) / 2, "\(control) is off the point grid")
			let visible = control.convert(control.bounds, to: root)
			XCTAssertGreaterThanOrEqual(root.bounds.width + 0.5, visible.maxX, "\(control) extends past its item view")
		}
		XCTAssertEqual(buddy.frame.size, NSSize(width: 48, height: 30))
		XCTAssertEqual(buddy.frame.origin.x.rounded(), buddy.frame.origin.x, "the buddy sits on a whole point")
		XCTAssertLessThanOrEqual(root.fittingSize.width, 1085)
	}
}
