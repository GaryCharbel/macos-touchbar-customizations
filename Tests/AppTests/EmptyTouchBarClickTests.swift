//
//  EmptyTouchBarClickTests.swift
//  AppTests
//
//  The test host has no Touch Bar views (`PrivateAPI.topLevelTouchBarView` is nil), so the
//  empty row has no button under the pointer. Moving and clicking must do nothing.
//

import XCTest
import PockKit
@testable import TouchbarCustomizations

final class EmptyTouchBarClickTests: XCTestCase {

	func testClickWithoutTouchBarViewDoesNothing() {
		XCTAssertNil(PrivateAPI.topLevelTouchBarView)
		let presenter = installRecordingPresenter()
		let controller: EmptyTouchBarController = EmptyTouchBarController.load()
		controller.isVisible = true
		let edge = PKScreenEdgeController(window: nil)
		let view = NSView()
		controller.updateCursorLocation(NSPoint(x: 10, y: 5))
		controller.screenEdgeController(edge, mouseClickAtLocation: NSPoint(x: 10, y: 5), in: view)
		// A click that pressed the button would have dismissed the row.
		XCTAssertTrue(controller.isVisible)
		XCTAssertEqual(presenter.totalCalls, 0)
	}
}
