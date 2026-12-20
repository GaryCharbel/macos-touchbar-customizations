//
//  MouseControllerPresentTests.swift
//  PockKitTests
//
//  `present()` must run `didLoad()` on the first present, and re-creating the screen-edge
//  controller must tear the old one down first, so there is never more than one live.
//  No real screen-edge window is built here: the fake has no window.
//

import XCTest
import AppKit
@testable import PockKit

/// Records `tearDown(invalidate:)`. Built with no window, so nothing appears on screen.
private final class FakeEdgeController: PKScreenEdgeController {
	var tearDowns = 0
	var invalidatedTearDowns = 0
	override func tearDown(invalidate: Bool = false) {
		tearDowns += 1
		if invalidate { invalidatedTearDowns += 1 }
	}
}

private final class CountingMouseController: PKTouchBarMouseController {
	var didLoadCount = 0
	var reloadCount = 0
	var built: [FakeEdgeController] = []
	let fakeParent = NSView()

	override var parentView: NSView? {
		get { return fakeParent }
		set { }
	}

	override func didLoad() {
		didLoadCount += 1
		super.didLoad()
	}

	override func reloadScreenEdgeController() {
		reloadCount += 1
		super.reloadScreenEdgeController()
	}

	override func makeScreenEdgeController(parentView: NSView) -> PKScreenEdgeController {
		let fake = FakeEdgeController(window: nil)
		built.append(fake)
		return fake
	}
}

final class MouseControllerPresentTests: XCTestCase {

	private func spinRunLoop(_ seconds: TimeInterval = 0.05) {
		RunLoop.main.run(until: Date().addingTimeInterval(seconds))
	}

	func testPresentRunsDidLoadAndBuildsEdgeController() {
		let controller = CountingMouseController()
		XCTAssertEqual(controller.didLoadCount, 0)
		controller.present()
		spinRunLoop()
		XCTAssertEqual(controller.didLoadCount, 1)
		XCTAssertEqual(controller.reloadCount, 1)
		XCTAssertNotNil(controller.edgeController)
		// A second present while visible does nothing.
		controller.present()
		spinRunLoop()
		XCTAssertEqual(controller.didLoadCount, 1)
		controller.dismiss()
	}

	func testReloadTearsDownOldEdgeController() throws {
		let controller = CountingMouseController()
		controller.reloadScreenEdgeController()
		controller.reloadScreenEdgeController()
		XCTAssertEqual(controller.built.count, 2)
		XCTAssertEqual(controller.built[0].invalidatedTearDowns, 1, "the first edge controller must be torn down before the second is built")
		XCTAssertTrue(controller.edgeController === controller.built[1])
		XCTAssertEqual(controller.built[1].tearDowns, 0)
	}
}
