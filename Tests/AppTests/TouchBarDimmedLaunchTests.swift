//
//  TouchBarDimmedLaunchTests.swift
//  AppTests
//
//  Issue #15: launched while the Touch Bar is idle-dimmed (DFR status bit 0x4),
//  the app presented its row into the dimmed bar. The system hides the Control
//  Strip while dimmed, so the row showed alone, laid out full width. The undim
//  swizzle (`markActiveFunctionRows(asDimmed: false)`) is the signal to present;
//  the launch path must wait for it instead of presenting blind.
//  Nothing here presents on a real Touch Bar.
//

import XCTest
@testable import TouchbarCustomizations

final class TouchBarDimmedLaunchTests: XCTestCase {

	override func setUp() {
		super.setUp()
		_ = makeIsolatedDefaults(for: self)
	}

	/// DFR status seen on Gary's Mac: 0x1 awake, 0x5 idle-dimmed (dimming step 4).
	func testDimmedStatusBlocksPresentation() {
		XCTAssertFalse(TouchBarPresentationGate.canPresent(dfrStatus: 0x5))
	}

	func testAwakeStatusAllowsPresentation() {
		XCTAssertTrue(TouchBarPresentationGate.canPresent(dfrStatus: 0x1))
	}

	/// Launching while dimmed must not build or present the row; the undim
	/// swizzle calls `prepareTouchBar()` when the bar wakes.
	func testLaunchWhileDimmedDefersTheRow() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBarAtLaunch(dfrStatus: { 0x5 })
		XCTAssertNil(AppController.shared.rowController)
		XCTAssertEqual(presenter.totalCalls, 0)
	}

	/// An unreadable status (symbol missing) keeps the old behaviour: present.
	func testMissingStatusAllowsPresentation() {
		XCTAssertTrue(TouchBarPresentationGate.canPresent(dfrStatus: nil))
	}

	func testLaunchWhileAwakePresentsTheRow() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBarAtLaunch(dfrStatus: { 0x1 })
		XCTAssertNotNil(AppController.shared.rowController)
		XCTAssertEqual(presenter.presented, 1)
	}

	/// A wake after a launch that already presented, with a new layout, must not orphan the first modal.
	func testPrepareTouchBarTwiceDismissesTheFirstRow() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBar()
		let first = AppController.shared.rowController
		XCTAssertEqual(first?.presentedLayout, .fullWidth)
		Preferences[.layoutStyle] = LayoutStyle.withControlStrip.rawValue
		AppController.shared.prepareTouchBar()
		XCTAssertFalse(first === AppController.shared.rowController)
		XCTAssertEqual(presenter.presented, 2)
		XCTAssertEqual(presenter.dismissed, 1, "the first row's system modal must be dismissed")
		AppController.shared.tearDownTouchBar()
		XCTAssertEqual(presenter.dismissed, 2)
	}

	/// A wake while the row is already up with the same layout leaves it alone: rebuilding it
	/// flashes the bar and, in Full width, writes the mode twice (two ControlStrip kills).
	func testPrepareTouchBarWithTheRowUpAndTheSameLayoutDoesNothing() {
		let presenter = installRecordingPresenter()
		Preferences[.layoutStyle] = LayoutStyle.fullWidth.rawValue
		AppController.shared.prepareTouchBar()
		let first = AppController.shared.rowController
		XCTAssertEqual(presenter.presentationModeWrites, [.app])
		AppController.shared.prepareTouchBar()
		XCTAssertTrue(first === AppController.shared.rowController)
		XCTAssertEqual(presenter.presented, 1)
		XCTAssertEqual(presenter.dismissed, 0)
		XCTAssertEqual(presenter.presentationModeWrites, [.app], "no mode write, so no ControlStrip kill")
	}

	/// A row that is built but not visible (minimized, or presented while locked) is rebuilt.
	func testPrepareTouchBarRebuildsARowThatIsNotVisible() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBar()
		AppController.shared.rowController?.minimize()
		AppController.shared.prepareTouchBar()
		XCTAssertEqual(presenter.presented, 2)
		XCTAssertTrue(AppController.shared.isVisible)
	}
}
