//
//  WidgetTogglesTests.swift
//  AppTests
//
//  Turning widgets on and off. Every test runs on in-memory defaults with a recording
//  presenter, so the row reload the toggle asks for never reaches the real Touch Bar.
//

import XCTest
@testable import TouchbarCustomizations

final class WidgetTogglesTests: XCTestCase {

	private let esc = BuiltInWidgets.escIdentifier
	private let launcher = BuiltInWidgets.launcherIdentifier

	override func setUp() {
		super.setUp()
		installRecordingPresenter()
	}

	func testTurningOffAddsOnce() {
		WidgetToggles.setEnabled(esc, false)
		WidgetToggles.setEnabled(esc, false)
		XCTAssertEqual(Preferences[.disabledWidgets] as [String], [esc])
		XCTAssertFalse(WidgetToggles.isEnabled(esc))
		XCTAssertTrue(WidgetToggles.isEnabled(launcher))
	}

	func testTurningOnRemoves() {
		Preferences[.disabledWidgets] = [esc, launcher]
		WidgetToggles.setEnabled(esc, true)
		XCTAssertEqual(Preferences[.disabledWidgets] as [String], [launcher])
		XCTAssertTrue(WidgetToggles.isEnabled(esc))
		WidgetToggles.setEnabled(esc, true)
		XCTAssertEqual(Preferences[.disabledWidgets] as [String], [launcher])
	}

	func testPostsReloadOnlyOnChange() {
		let first = expectation(forNotification: .shouldReloadRow, object: nil)
		first.assertForOverFulfill = true
		WidgetToggles.setEnabled(esc, false)
		wait(for: [first], timeout: 1)

		let second = expectation(forNotification: .shouldReloadRow, object: nil)
		second.isInverted = true
		WidgetToggles.setEnabled(esc, false)
		wait(for: [second], timeout: 0.3)
	}

	func testTurningOffAnOffWidgetChangesNothing() {
		Preferences[.disabledWidgets] = [esc, launcher]
		let none = expectation(forNotification: .shouldReloadRow, object: nil)
		none.isInverted = true
		WidgetToggles.setEnabled(esc, false)
		wait(for: [none], timeout: 0.3)
		XCTAssertEqual(Preferences[.disabledWidgets] as [String], [esc, launcher])
	}

	func testListFollowsRegistryOrder() {
		let registry = BuiltInWidgets.all.map(\.bundleIdentifier)
		let manager = WidgetsManagerViewController()
		_ = manager.view
		XCTAssertEqual(manager.listedIdentifiers, registry)
		let preferences = PreferencesViewController()
		_ = preferences.view
		XCTAssertEqual(preferences.widgetRows.map(\.widgetIdentifier), registry)
	}

	/// The lists keep the order they are given: a reversed, non-alphabetical list stays reversed.
	func testListsNeverSort() {
		let reversed = Array(BuiltInWidgets.all.reversed())
		XCTAssertNotEqual(reversed.map(\.name), reversed.map(\.name).sorted(), "the sample must not be alphabetical")
		let manager = WidgetsManagerViewController()
		manager.widgetSource = { reversed }
		_ = manager.view
		XCTAssertEqual(manager.listedIdentifiers, reversed.map(\.bundleIdentifier))
		let preferences = PreferencesViewController()
		preferences.widgetSource = { reversed }
		_ = preferences.view
		XCTAssertEqual(preferences.widgetRows.map(\.widgetIdentifier), reversed.map(\.bundleIdentifier))
	}

	/// Flipping the selected widget's switch updates the detail pane: its preferences go
	/// away while it is off and come back when it is on again.
	func testSelectedWidgetPaneFollowsItsSwitch() throws {
		let manager = WidgetsManagerViewController()
		manager.initialSelection = launcher
		// In a window (built, never shown), as in the app: the table keeps its selection there.
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 840, height: 500), styleMask: [.titled], backing: .buffered, defer: true)
		window.contentViewController = manager
		defer { window.contentViewController = nil }
		XCTAssertTrue(manager.showsPreferencesPane)
		let cell = try XCTUnwrap(manager.tableView(manager.tableView, viewFor: nil, row: 1) as? PKWidgetCellView)
		XCTAssertEqual(cell.widgetIdentifier, launcher)

		XCTAssertTrue(cell.toggle.accessibilityPerformPress())
		let off = expectation(for: NSPredicate { _, _ in
			!manager.showsPreferencesPane && !manager.widgetPreferencesStatusLabel.isHidden
				&& manager.widgetPreferencesStatusLabel.stringValue.contains("LAUNCHER IS OFF")
		}, evaluatedWith: nil)
		wait(for: [off], timeout: 2)

		XCTAssertTrue(cell.toggle.accessibilityPerformPress())
		let on = expectation(for: NSPredicate { _, _ in
			manager.showsPreferencesPane && manager.widgetPreferencesStatusLabel.isHidden
		}, evaluatedWith: nil)
		wait(for: [on], timeout: 2)
	}

	func testSwitchTurnsWidgetOffAndOn() throws {
		let preferences = PreferencesViewController()
		_ = preferences.view
		let row = try XCTUnwrap(preferences.widgetRows.first { $0.widgetIdentifier == esc })
		XCTAssertTrue(row.toggle.isOn)
		XCTAssertEqual(row.toggle.accessibilityLabel(), "Esc")
		XCTAssertEqual(row.toggle.accessibilityValue() as? NSNumber, 1)
		XCTAssertTrue(row.toggle.accessibilityPerformPress())
		XCTAssertFalse(row.toggle.isOn)
		XCTAssertEqual(row.toggle.accessibilityValue() as? NSNumber, 0)
		XCTAssertEqual(row.stateLabel.stringValue, "OFF")
		XCTAssertEqual(Preferences[.disabledWidgets] as [String], [esc])
		XCTAssertTrue(row.toggle.accessibilityPerformPress())
		XCTAssertEqual(Preferences[.disabledWidgets] as [String], [])
		XCTAssertEqual(row.stateLabel.stringValue, "ON")
	}
}
