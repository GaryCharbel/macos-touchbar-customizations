//
//  RowToggleAvailabilityTests.swift
//  AppTests
//
//  Double-Control while the Touch Bar cannot show the row. While locked the row is down
//  (the lock dims the bar, and the dim swizzle tears the row down) and `present()` returns
//  early, so every press took the "show" branch: it cleared the user's hide and the unlock
//  brought the row back. While idle-dimmed the same branch presented into the dimmed bar,
//  where the row shows without the Control Strip (#15).
//  The lock, the dim swizzle and the DFR status are stubs; nothing reaches the real bar.
//

import XCTest
@testable import TouchbarCustomizations

final class RowToggleAvailabilityTests: XCTestCase {

	private var presenter: RecordingSystemModalPresenter!
	private var status: UInt32? = 0x1

	override func setUp() {
		super.setUp()
		presenter = installRecordingPresenter()
		let controller = AppController.shared
		let previousDim = controller.markTouchBarDimmed
		let previousStatus = controller.dfrStatus
		// Stands in for the dim swizzle: dimming tears the row down.
		controller.markTouchBarDimmed = { dimmed in
			if dimmed {
				AppController.shared.tearDownTouchBar()
			}
		}
		controller.dfrStatus = { [unowned self] in self.status }
		addTeardownBlock {
			controller.markTouchBarDimmed = previousDim
			controller.dfrStatus = previousStatus
			if controller.isLocked {
				controller.screenDidUnlock()
			}
		}
	}

	/// Locked: one press hides the row, and the unlock keeps it hidden.
	func testToggleWhileLockedHidesTheRow() {
		AppController.shared.prepareTouchBar()
		AppController.shared.screenDidLock()
		XCTAssertFalse(AppController.shared.isVisible)
		AppController.shared.toggleVisibility()
		XCTAssertTrue(AppController.shared.isHiddenByUser)
		AppController.shared.screenDidUnlock()
		XCTAssertEqual(presenter.presented, 1, "the unlock must not undo a hide made while locked")
		XCTAssertFalse(AppController.shared.isVisible)
	}

	/// Locked: two presses cancel out, and the unlock shows the row.
	func testTwoTogglesWhileLockedShowTheRowAtUnlock() {
		AppController.shared.prepareTouchBar()
		AppController.shared.screenDidLock()
		AppController.shared.toggleVisibility()
		AppController.shared.toggleVisibility()
		XCTAssertFalse(AppController.shared.isHiddenByUser)
		XCTAssertEqual(presenter.presented, 1, "nothing is presented while locked")
		AppController.shared.screenDidUnlock()
		XCTAssertEqual(presenter.presented, 2)
		XCTAssertTrue(AppController.shared.isVisible)
	}

	/// A row still up while locked (the dim swizzle did not run) is dismissed by a press.
	func testToggleDismissesARowStillVisibleWhileLocked() {
		AppController.shared.markTouchBarDimmed = { _ in }
		AppController.shared.prepareTouchBar()
		AppController.shared.screenDidLock()
		XCTAssertTrue(AppController.shared.isVisible)
		AppController.shared.toggleVisibility()
		XCTAssertEqual(presenter.dismissed, 1)
		XCTAssertFalse(AppController.shared.isVisible)
		XCTAssertTrue(AppController.shared.isHiddenByUser)
	}

	/// Idle-dimmed (DFR bit 0x4): a press never presents; it hides, and the undim keeps it hidden.
	func testToggleWhileDimmedDoesNotPresent() {
		AppController.shared.prepareTouchBar()
		status = 0x5
		AppController.shared.markTouchBarDimmed(true)
		AppController.shared.toggleVisibility()
		XCTAssertEqual(presenter.presented, 1, "presenting into a dimmed bar hides the Control Strip (#15)")
		XCTAssertTrue(AppController.shared.isHiddenByUser)
		status = 0x1
		AppController.shared.touchBarDidWake()
		XCTAssertEqual(presenter.presented, 1)
	}

	/// Idle-dimmed after a hide: a press asks for the row back, and the undim shows it.
	func testToggleWhileDimmedAfterHideShowsTheRowAtUndim() {
		AppController.shared.prepareTouchBar()
		AppController.shared.toggleVisibility()
		status = 0x5
		AppController.shared.toggleVisibility()
		XCTAssertFalse(AppController.shared.isHiddenByUser)
		XCTAssertEqual(presenter.presented, 1)
		status = 0x1
		AppController.shared.touchBarDidWake()
		XCTAssertEqual(presenter.presented, 2)
		XCTAssertTrue(AppController.shared.isVisible)
	}

	/// Unlock with no row (the lock tore it down) while the bar is still idle-dimmed: presenting
	/// now shows the row without the Control Strip (#15). It waits, and the undim presents it.
	func testUnlockWhileDimmedWaitsForTheUndim() {
		AppController.shared.prepareTouchBar()
		AppController.shared.screenDidLock()
		XCTAssertNil(AppController.shared.rowController)
		status = 0x5
		AppController.shared.screenDidUnlock()
		XCTAssertEqual(presenter.presented, 1, "no present into a dimmed bar")
		XCTAssertFalse(AppController.shared.isLocked)
		status = 0x1
		AppController.shared.touchBarDidWake()
		XCTAssertEqual(presenter.presented, 2)
		XCTAssertTrue(AppController.shared.isVisible)
	}

	/// Unlock with no row and the bar awake presents straight away (the old nil-controller skip).
	func testUnlockWithNoRowPresentsWhenTheBarIsAwake() {
		AppController.shared.prepareTouchBar()
		AppController.shared.screenDidLock()
		XCTAssertNil(AppController.shared.rowController)
		AppController.shared.screenDidUnlock()
		XCTAssertEqual(presenter.presented, 2)
		XCTAssertTrue(AppController.shared.isVisible)
	}
}
