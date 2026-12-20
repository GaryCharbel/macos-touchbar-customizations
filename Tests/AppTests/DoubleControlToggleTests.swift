//
//  DoubleControlToggleTests.swift
//  AppTests
//
//  Double-Control is Gary's only way between his row and the system Touch Bar (the
//  system close box stays hidden). `toggleVisibility()` hid the row only when
//  `NSFunctionRow.activeFunctionRows().count > 1`; with the one row this app has,
//  the count is 1, so it took the `reload` branch: dismiss, 0.1 s, present again.
//  Nothing here reaches the real Touch Bar (recording presenter).
//

import XCTest
@testable import TouchbarCustomizations

final class DoubleControlToggleTests: XCTestCase {

	override func setUp() {
		super.setUp()
		_ = makeIsolatedDefaults(for: self)
	}

	/// One press with the row up hides it, and nothing puts it back.
	func testToggleHidesAVisibleRow() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBar()
		XCTAssertEqual(presenter.presented, 1)
		AppController.shared.toggleVisibility()
		RunLoop.main.run(until: Date().addingTimeInterval(0.3))
		XCTAssertEqual(presenter.dismissed, 1)
		XCTAssertEqual(presenter.presented, 1, "hiding must not present the row again")
		XCTAssertNil(AppController.shared.rowController)
	}

	/// A second press brings the row back.
	func testSecondToggleShowsTheRowAgain() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBar()
		AppController.shared.toggleVisibility()
		AppController.shared.toggleVisibility()
		XCTAssertEqual(presenter.presented, 2)
		XCTAssertEqual(presenter.dismissed, 1)
		XCTAssertNotNil(AppController.shared.rowController)
	}

	/// An idle-dim wake after a hide must not bring the row back.
	func testWakeAfterHideKeepsTheRowHidden() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBar()
		AppController.shared.toggleVisibility()
		AppController.shared.touchBarDidWake()
		XCTAssertNil(AppController.shared.rowController)
		XCTAssertEqual(presenter.presented, 1)
	}

	/// Unlocking after a hide must not bring the row back.
	func testUnlockAfterHideKeepsTheRowHidden() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBar()
		AppController.shared.toggleVisibility()
		AppController.shared.screenDidUnlock()
		XCTAssertNil(AppController.shared.rowController)
		XCTAssertEqual(presenter.presented, 1)
	}

	/// A wake or unlock without a user hide presents the row, even with no row yet.
	func testWakeAndUnlockWithoutHidePresent() {
		let presenter = installRecordingPresenter()
		AppController.shared.touchBarDidWake()
		XCTAssertEqual(presenter.presented, 1)
		AppController.shared.tearDownTouchBar()
		AppController.shared.screenDidUnlock()
		XCTAssertEqual(presenter.presented, 2)
		XCTAssertNotNil(AppController.shared.rowController)
	}

	/// Showing the row again clears the hide, so a later wake presents.
	func testShowAfterHideClearsTheHide() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBar()
		AppController.shared.toggleVisibility()
		AppController.shared.toggleVisibility()
		XCTAssertFalse(AppController.shared.isHiddenByUser)
		AppController.shared.tearDownTouchBar()
		let before = presenter.presented
		AppController.shared.touchBarDidWake()
		XCTAssertEqual(presenter.presented, before + 1, "a wake after a show must present")
	}

	/// An explicit reload (Preferences, Widgets manager, menu Reload, reload notification)
	/// shows the row and clears the hide.
	func testReloadAfterHideShowsTheRowAndClearsTheHide() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBar()
		AppController.shared.toggleVisibility()
		XCTAssertNil(AppController.shared.rowController)
		AppController.shared.reload(shouldReloadWidgets: false)
		XCTAssertNotNil(AppController.shared.rowController)
		XCTAssertEqual(presenter.presented, 2)
		XCTAssertFalse(AppController.shared.isHiddenByUser)
		AppController.shared.tearDownTouchBar()
		AppController.shared.touchBarDidWake()
		XCTAssertEqual(presenter.presented, 3)
	}
}
