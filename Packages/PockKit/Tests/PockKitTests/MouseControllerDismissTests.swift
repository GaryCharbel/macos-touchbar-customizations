//
//  MouseControllerDismissTests.swift
//  PockKitTests
//

import XCTest
import AppKit
@testable import PockKit

/// A mouse controller whose `parentView` is `nil`, as it is whenever the process has no
/// Touch Bar view (lid closed, external display only, TouchBarServer restarting, CI).
private final class NoTouchBarMouseController: PKTouchBarMouseController {
	override var parentView: NSView? {
		get { return nil }
		set { /* no Touch Bar: nothing to keep */ }
	}
}

final class MouseControllerDismissTests: XCTestCase {

	private func spinRunLoop(_ seconds: TimeInterval = 0.1) {
		RunLoop.main.run(until: Date().addingTimeInterval(seconds))
	}

	/// Load (which schedules the screen-edge setup), then dismiss twice with no Touch Bar.
	/// This is the life cycle the app's empty row goes through when its button is tapped.
	func testDismissWithNilParentViewDoesNotTrap() {
		let controller = NoTouchBarMouseController()
		controller.didLoad()
		controller.isVisible = true
		controller.dismiss()
		controller.dismiss()
		spinRunLoop()
		XCTAssertFalse(controller.isVisible)
		XCTAssertNil(controller.edgeController)
		XCTAssertNil(controller.cursorView)
	}

	/// Re-creating the screen-edge controller without a Touch Bar must not trap and must leave none.
	func testReloadScreenEdgeControllerWithNilParentViewDoesNotTrap() {
		let controller = NoTouchBarMouseController()
		controller.reloadScreenEdgeController()
		XCTAssertNil(controller.edgeController)
		XCTAssertEqual(controller.visibleRectWidth, 0)
	}

	/// Showing the cursor or dragging info without a Touch Bar must not trap.
	func testShowCursorWithNilParentViewDoesNotTrap() {
		let controller = NoTouchBarMouseController()
		controller.showCursor(.arrow, at: NSPoint(x: 10, y: 0))
		controller.showCursor(nil, at: nil)
		XCTAssertNil(controller.cursorView)
	}

	/// A subclass that reads `parentView` from `updateCursorLocation` (nil without a Touch Bar)
	/// must not trap when the cursor is shown or hidden.
	func testDismissReadsParentViewThroughUpdateCursorLocation() {
		final class ReadingController: PKTouchBarMouseController {
			var reads = 0
			override var parentView: NSView? {
				get { return nil }
				set { }
			}
			override func updateCursorLocation(_ location: NSPoint?) {
				reads += 1
				XCTAssertNil(parentView)
				super.updateCursorLocation(location)
			}
		}
		let controller = ReadingController()
		controller.isVisible = true
		controller.showCursor(.arrow, at: NSPoint(x: 1, y: 1))
		controller.dismiss()
		XCTAssertGreaterThan(controller.reads, 0)
		XCTAssertFalse(controller.isVisible)
	}
}
