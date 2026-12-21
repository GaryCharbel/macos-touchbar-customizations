//
//  PresentationModeRecoveryTests.swift
//  AppTests
//
//  Issue #15: the system Touch Bar mode (`com.apple.touchbar.agent` PresentationModeGlobal)
//  was restored only by the row's dismiss. A killed run skipped it and left the app's mode
//  ("app" hides the Control Strip). If the user's mode was not yet recorded, the next launch
//  recorded that stale "app" as the user's own mode, so every later quit "restored" it.
//  The mode the app replaces is now saved in its own defaults until it is put back.
//  Nothing here writes the real presentation mode: the recording presenter stands in.
//

import XCTest
@testable import TouchbarCustomizations

final class PresentationModeRecoveryTests: XCTestCase {

	private var savedKey: String { Preferences.Keys.presentationModeToRestore.rawValue }
	private var userKey: String { Preferences.Keys.userDefinedPresentationMode.rawValue }

	// MARK: Launch

	/// A stale "app" left by a killed run, with the original saved: the target is the original,
	/// and it, not the stale mode, becomes the user's recorded mode.
	func testLaunchWithStaleAppModeAndSavedOriginalTargetsTheOriginal() {
		let store = makeIsolatedDefaults(for: self)
		store.set(PresentationMode.appWithControlStrip.rawValue, forKey: savedKey)
		let launch = PresentationModeRecovery.resolveAtLaunch(currentMode: .app)
		XCTAssertEqual(launch.target, .appWithControlStrip)
		XCTAssertTrue(launch.isStale)
		XCTAssertEqual(Preferences[.userDefinedPresentationMode] as PresentationMode, .appWithControlStrip)
	}

	/// A clean first launch records the system's current mode as the user's.
	func testCleanFirstLaunchRecordsTheCurrentMode() {
		_ = makeIsolatedDefaults(for: self)
		let launch = PresentationModeRecovery.resolveAtLaunch(currentMode: .functionKeys)
		XCTAssertEqual(launch.target, .functionKeys)
		XCTAssertFalse(launch.isStale)
		XCTAssertEqual(Preferences[.userDefinedPresentationMode] as PresentationMode, .functionKeys)
	}

	/// A mode the user chose in Preferences wins over the saved original.
	func testLaunchKeepsTheUsersChosenMode() {
		let store = makeIsolatedDefaults(for: self)
		store.set(PresentationMode.functionKeys.rawValue, forKey: userKey)
		store.set(PresentationMode.appWithControlStrip.rawValue, forKey: savedKey)
		let launch = PresentationModeRecovery.resolveAtLaunch(currentMode: .app)
		XCTAssertEqual(launch.target, .functionKeys)
		XCTAssertTrue(launch.isStale)
	}

	// MARK: Present and dismiss

	/// The first change saves the mode it replaces.
	func testPresentSavesTheReplacedMode() {
		let presenter = installRecordingPresenter()
		presenter.currentMode = .appWithControlStrip
		Preferences[.layoutStyle] = LayoutStyle.fullWidth.rawValue
		Preferences[.userDefinedPresentationMode] = PresentationMode.appWithControlStrip.rawValue
		AppController.shared.prepareTouchBar()
		XCTAssertEqual(presenter.presentationModeWrites, [.app])
		XCTAssertEqual(Preferences.store.object(forKey: savedKey) as? String, "appWithControlStrip")
	}

	/// A killed run, then a launch that finds the stale "app": the saved original is kept.
	func testPresentOverAStaleModeKeepsTheSavedOriginal() {
		let presenter = installRecordingPresenter()
		Preferences.store.set(PresentationMode.appWithControlStrip.rawValue, forKey: savedKey)
		presenter.currentMode = .app
		Preferences[.layoutStyle] = LayoutStyle.fullWidth.rawValue
		AppController.shared.prepareTouchBar()
		XCTAssertEqual(Preferences.store.object(forKey: savedKey) as? String, "appWithControlStrip")
	}

	/// A normal dismiss restores the user's mode and forgets the saved one.
	func testDismissRestoresAndClearsTheSavedMode() {
		let presenter = installRecordingPresenter()
		presenter.currentMode = .appWithControlStrip
		Preferences[.layoutStyle] = LayoutStyle.fullWidth.rawValue
		Preferences[.userDefinedPresentationMode] = PresentationMode.appWithControlStrip.rawValue
		AppController.shared.prepareTouchBar()
		AppController.shared.tearDownTouchBar()
		XCTAssertEqual(presenter.presentationModeWrites, [.app, .appWithControlStrip])
		XCTAssertNil(Preferences.store.object(forKey: savedKey))
	}

	/// Kill, relaunch, quit: the quit restores the original even though the relaunch found "app".
	func testKillThenRelaunchThenQuitRestoresTheOriginal() {
		let presenter = installRecordingPresenter()
		presenter.currentMode = .appWithControlStrip
		Preferences[.layoutStyle] = LayoutStyle.fullWidth.rawValue
		// First run: never recorded the user's mode yet (fresh install), presents, then is killed.
		_ = PresentationModeRecovery.resolveAtLaunch(currentMode: presenter.currentMode)
		AppController.shared.prepareTouchBar()
		XCTAssertEqual(presenter.currentMode, .app)
		// A preferences reset (or a first run that died before recording) loses the user's mode.
		Preferences.store.removeObject(forKey: userKey)
		// Second run.
		let launch = PresentationModeRecovery.resolveAtLaunch(currentMode: presenter.currentMode)
		XCTAssertEqual(launch.target, .appWithControlStrip)
		AppController.shared.prepareTouchBar()
		AppController.shared.tearDownTouchBar()
		XCTAssertEqual(presenter.currentMode, .appWithControlStrip)
		XCTAssertNil(Preferences.store.object(forKey: savedKey))
	}

	/// With no recorded user mode and nothing saved, dismiss never writes "undefined" to the agent.
	func testDismissNeverWritesUndefined() {
		let presenter = installRecordingPresenter()
		presenter.currentMode = .app
		Preferences[.layoutStyle] = LayoutStyle.fullWidth.rawValue
		AppController.shared.prepareTouchBar()
		AppController.shared.tearDownTouchBar()
		XCTAssertFalse(presenter.presentationModeWrites.contains(.undefined))
	}

	/// Launched while dimmed (the row waits for the undim) after a kill: put the user's mode back now.
	func testDimmedLaunchAfterAKillRestoresTheUsersMode() {
		let presenter = installRecordingPresenter()
		presenter.currentMode = .app
		Preferences.store.set(PresentationMode.appWithControlStrip.rawValue, forKey: savedKey)
		Preferences[.userDefinedPresentationMode] = PresentationMode.appWithControlStrip.rawValue
		AppController.shared.prepareTouchBarAtLaunch(dfrStatus: { 0x5 })
		XCTAssertNil(AppController.shared.rowController)
		XCTAssertEqual(presenter.presentationModeWrites, [.appWithControlStrip])
		XCTAssertNil(Preferences.store.object(forKey: savedKey))
	}

	/// A clean dimmed launch writes nothing.
	func testCleanDimmedLaunchWritesNothing() {
		let presenter = installRecordingPresenter()
		AppController.shared.prepareTouchBarAtLaunch(dfrStatus: { 0x5 })
		XCTAssertEqual(presenter.totalCalls, 0)
	}

	// MARK: SIGTERM

	/// `kill` (SIGTERM) runs the normal quit, so the mode is restored before the process ends.
	func testSIGTERMRunsTheTerminationHandler() {
		let fired = expectation(description: "SIGTERM handled")
		let handler = TerminationSignalHandler(signals: [SIGTERM]) { fired.fulfill() }
		addTeardownBlock { handler.cancel() }
		kill(getpid(), SIGTERM)
		wait(for: [fired], timeout: 2)
	}
}
