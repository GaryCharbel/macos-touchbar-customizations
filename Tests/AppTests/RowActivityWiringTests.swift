//
//  RowActivityWiringTests.swift
//  AppTests
//
//  How AppController feeds RowActivity.shared. The Touch Bar view lookup and the
//  delayed retries are injected: nothing waits for real time or reads the real bar.
//

import XCTest
@testable import TouchbarCustomizations

final class RowActivityWiringTests: XCTestCase {

	private var scheduled: [(delay: TimeInterval, block: () -> Void)] = []
	private var viewLookups = 0
	private var touchBarView: NSView?

	override func setUp() {
		super.setUp()
		installRecordingPresenter()
		scheduled = []
		viewLookups = 0
		touchBarView = nil
		let controller = AppController.shared
		let schedule = controller.scheduleAfter
		let lookup = controller.topLevelTouchBarView
		controller.scheduleAfter = { [unowned self] in self.scheduled.append(($0, $1)) }
		controller.topLevelTouchBarView = { [unowned self] in
			self.viewLookups += 1
			return self.touchBarView
		}
		// Runs before the presenter's teardown block (LIFO), which tears the row down.
		addTeardownBlock {
			controller.scheduleAfter = schedule
			controller.topLevelTouchBarView = lookup
		}
	}

	private var isActive: Bool { RowActivity.shared.isActive }

	func testRetriesThenTreatsAVisibleRowAsAvailable() {
		AppController.shared.prepareTouchBar()
		XCTAssertEqual(AppController.shared.rowController?.isVisible, true)
		XCTAssertFalse(isActive, "no Touch Bar view yet")
		XCTAssertEqual(scheduled.map(\.delay), [0.3, 1, 3])
		scheduled[0].block()
		XCTAssertFalse(isActive)
		scheduled[1].block()
		XCTAssertFalse(isActive)
		scheduled[2].block()
		XCTAssertTrue(isActive, "a visible row never leaves the clock frozen")
	}

	func testRetryPicksUpTheViewWhenItAppears() {
		AppController.shared.prepareTouchBar()
		XCTAssertFalse(isActive)
		touchBarView = NSView()
		scheduled[0].block()
		XCTAssertTrue(isActive)
		let lookups = viewLookups
		scheduled[1].block()
		scheduled[2].block()
		XCTAssertEqual(viewLookups, lookups, "no more work once available")
		XCTAssertTrue(isActive)
	}

	func testRetryStopsWhenTheRowIsHidden() {
		AppController.shared.prepareTouchBar()
		AppController.shared.tearDownTouchBar()
		scheduled.forEach { $0.block() }
		XCTAssertFalse(isActive)
	}

	/// The exit-customization path presents the row directly; it gets its own retries.
	func testCustomizationExitPathRetries() throws {
		AppController.shared.prepareTouchBar()
		let row = try XCTUnwrap(AppController.shared.rowController)
		let firstChain = scheduled
		row.minimize()
		XCTAssertFalse(isActive)
		scheduled = []
		row.present()
		XCTAssertEqual(scheduled.map(\.delay), [0.3, 1, 3])
		// A stale chain from the earlier present does nothing.
		firstChain.forEach { $0.block() }
		XCTAssertFalse(isActive)
		scheduled.forEach { $0.block() }
		XCTAssertTrue(isActive)
	}

	/// Availability is only looked up for a visible row.
	func testNoViewLookupWithoutAVisibleRow() {
		AppController.shared.tearDownTouchBar()
		AppController.shared.refreshRowActivity()
		XCTAssertEqual(viewLookups, 0)
		XCTAssertFalse(isActive)
	}

	func testDisplayAndSystemSleepAreSeparate() {
		let controller = AppController.shared
		addTeardownBlock {
			controller.sleepStateDidChange(NSWorkspace.screensDidWakeNotification)
			controller.sleepStateDidChange(NSWorkspace.didWakeNotification)
		}
		controller.sleepStateDidChange(NSWorkspace.screensDidSleepNotification)
		controller.sleepStateDidChange(NSWorkspace.willSleepNotification)
		XCTAssertTrue(controller.isScreenAsleep)
		controller.sleepStateDidChange(NSWorkspace.didWakeNotification)
		XCTAssertTrue(controller.isScreenAsleep, "displays still asleep")
		controller.sleepStateDidChange(NSWorkspace.screensDidWakeNotification)
		XCTAssertFalse(controller.isScreenAsleep)
		controller.sleepStateDidChange(NSWorkspace.willSleepNotification)
		controller.sleepStateDidChange(NSWorkspace.screensDidWakeNotification)
		XCTAssertTrue(controller.isScreenAsleep, "system still asleep")
		controller.sleepStateDidChange(NSWorkspace.didWakeNotification)
		XCTAssertFalse(controller.isScreenAsleep)
	}

}
