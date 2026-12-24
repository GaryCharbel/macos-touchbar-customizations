//
//  TouchBarRowItemsTests.swift
//  AppTests
//
//  The row's item list. A fresh install has no saved `CurrentItems`, so NSTouchBar
//  falls back to `defaultItemIdentifiers`: those must be the enabled built-in
//  widgets, or the row starts (and stays) empty.
//

import XCTest
import PockKit
@testable import TouchbarCustomizations

final class TouchBarRowItemsTests: XCTestCase {

	override func setUp() {
		super.setUp()
		_ = makeIsolatedDefaults(for: self)
	}

	func testDefaultRowIsTheEnabledBuiltInWidgets() throws {
		let controller = RowTouchBarController()
		let touchBar = try XCTUnwrap(controller.makeTouchBar())
		XCTAssertEqual(Array(touchBar.defaultItemIdentifiers.map(\.rawValue).prefix(2)),
					   [BuiltInWidgets.escIdentifier, BuiltInWidgets.launcherIdentifier])
	}

	func testDisabledWidgetIsNotInTheDefaultRow() throws {
		Preferences[.disabledWidgets] = [BuiltInWidgets.escIdentifier]
		let controller = RowTouchBarController()
		let touchBar = try XCTUnwrap(controller.makeTouchBar())
		XCTAssertFalse(touchBar.defaultItemIdentifiers.map(\.rawValue).contains(BuiltInWidgets.escIdentifier))
	}

	/// The row's bar can make the Esc item as soon as it exists, not only after `present()`.
	func testRowMakesTheEscItem() throws {
		let controller = RowTouchBarController()
		let touchBar = try XCTUnwrap(controller.makeTouchBar())
		let identifier = NSTouchBarItem.Identifier(BuiltInWidgets.escIdentifier)
		XCTAssertTrue(touchBar.customizationAllowedItemIdentifiers.contains(identifier))
		let item = controller.touchBar(touchBar, makeItemForIdentifier: identifier)
		XCTAssertTrue(item is PKWidgetTouchBarItem)
	}

	// MARK: Turning a widget off keeps its place

	private let esc = NSTouchBarItem.Identifier(BuiltInWidgets.escIdentifier)

	func testDisabledWidgetStaysAllowed() throws {
		Preferences[.disabledWidgets] = [BuiltInWidgets.escIdentifier]
		let controller = RowTouchBarController()
		let touchBar = try XCTUnwrap(controller.makeTouchBar())
		XCTAssertTrue(touchBar.customizationAllowedItemIdentifiers.contains(esc))
		XCTAssertTrue(controller.allowedCustomizationIdentifiers.contains(esc))
	}

	func testDisabledWidgetKeepsItsSlot() throws {
		Preferences[.disabledWidgets] = [BuiltInWidgets.escIdentifier]
		let controller = RowTouchBarController()
		let touchBar = try XCTUnwrap(controller.makeTouchBar())
		let item = try XCTUnwrap(controller.touchBar(touchBar, makeItemForIdentifier: esc) as? DisabledWidgetTouchBarItem)
		XCTAssertEqual(item.view.fittingSize.width, 0)
		XCTAssertEqual(item.customizationLabel, "Esc (off)")
	}

	func testReEnabledWidgetComesBack() throws {
		Preferences[.disabledWidgets] = [BuiltInWidgets.escIdentifier]
		let controller = RowTouchBarController()
		let touchBar = try XCTUnwrap(controller.makeTouchBar())
		XCTAssertTrue(controller.touchBar(touchBar, makeItemForIdentifier: esc) is DisabledWidgetTouchBarItem)
		Preferences[.disabledWidgets] = []
		let again = try XCTUnwrap(controller.makeTouchBar())
		XCTAssertTrue(controller.touchBar(again, makeItemForIdentifier: esc) is PKWidgetTouchBarItem)
	}

	func testVisibilityPriorities() throws {
		let controller = RowTouchBarController()
		let touchBar = try XCTUnwrap(controller.makeTouchBar())
		let launcher = NSTouchBarItem.Identifier(BuiltInWidgets.launcherIdentifier)
		XCTAssertEqual(controller.touchBar(touchBar, makeItemForIdentifier: esc)?.visibilityPriority, .high)
		XCTAssertEqual(controller.touchBar(touchBar, makeItemForIdentifier: launcher)?.visibilityPriority, .high)
	}

	func testDefaultRowOrder() {
		let row = BuiltInWidgets.defaultRow(registered: [BuiltInWidgets.identifier("esc"), BuiltInWidgets.identifier("launcher")], disabled: [])
		XCTAssertEqual(row.map(\.rawValue), [BuiltInWidgets.identifier("esc"), BuiltInWidgets.identifier("launcher")])
	}

	func testDefaultRowKeepsFlexibleSpaceBetweenItems() {
		let row = BuiltInWidgets.defaultRow(registered: ["esc", "launcher", "clock"].map(BuiltInWidgets.identifier), disabled: [])
		XCTAssertEqual(row, [BuiltInWidgets.identifier("esc"), BuiltInWidgets.identifier("launcher")].map { NSTouchBarItem.Identifier($0) }
					   + [.flexibleSpace, NSTouchBarItem.Identifier(BuiltInWidgets.identifier("clock"))])
	}

	func testDefaultRowPutsVolumeAfterNowPlaying() {
		let row = BuiltInWidgets.defaultRow(registered: BuiltInWidgets.all.map(\.bundleIdentifier), disabled: [])
		let expected: [NSTouchBarItem.Identifier] = [
			NSTouchBarItem.Identifier(BuiltInWidgets.identifier("esc")),
			NSTouchBarItem.Identifier(BuiltInWidgets.identifier("launcher")),
			.flexibleSpace,
			NSTouchBarItem.Identifier(BuiltInWidgets.identifier("now-playing")),
			NSTouchBarItem.Identifier(BuiltInWidgets.identifier("volume")),
			NSTouchBarItem.Identifier(BuiltInWidgets.identifier("battery")),  // new: just before the Buddy
			NSTouchBarItem.Identifier(BuiltInWidgets.identifier("buddy")),
			NSTouchBarItem.Identifier(BuiltInWidgets.identifier("clock"))
		]
		XCTAssertEqual(row, expected)
	}

	/// Discord is registered, normal priority, offered in Customize, and not in a fresh
	/// install's row (Gary adds it after Volume).
	func testDiscordIsRegisteredButNotInTheDefaultRow() throws {
		let info = try XCTUnwrap(BuiltInWidgets.all.first { $0.bundleIdentifier == BuiltInWidgets.discordIdentifier })
		XCTAssertEqual(info.name, "Discord")
		XCTAssertEqual(BuiltInWidgets.discordIdentifier, "com.garycharbel.touchbar-customizations.discord")
		let row = BuiltInWidgets.defaultRow(registered: BuiltInWidgets.all.map(\.bundleIdentifier), disabled: [])
		XCTAssertFalse(row.contains(NSTouchBarItem.Identifier(BuiltInWidgets.discordIdentifier)))
		let controller = RowTouchBarController()
		XCTAssertTrue(controller.allowedCustomizationIdentifiers.contains(NSTouchBarItem.Identifier(BuiltInWidgets.discordIdentifier)))
		let touchBar = try XCTUnwrap(controller.makeTouchBar())
		let item = controller.touchBar(touchBar, makeItemForIdentifier: NSTouchBarItem.Identifier(BuiltInWidgets.discordIdentifier))
		XCTAssertEqual(item?.visibilityPriority, .normal)
	}

	func testDefaultRowDropsDanglingFlexibleSpace() {
		let row = BuiltInWidgets.defaultRow(registered: ["esc", "launcher"].map(BuiltInWidgets.identifier), disabled: [])
		XCTAssertFalse(row.contains(.flexibleSpace))
	}

	func testBlankCheckCountsOnlyEnabledItems() throws {
		Preferences[.disabledWidgets] = BuiltInWidgets.all.map(\.bundleIdentifier)
		let controller = RowTouchBarController()
		let touchBar = try XCTUnwrap(controller.makeTouchBar())
		touchBar.defaultItemIdentifiers = [esc, .flexibleSpace]
		controller.touchBar = touchBar
		XCTAssertTrue(controller.rowIsBlank)
		Preferences[.disabledWidgets] = [BuiltInWidgets.launcherIdentifier]
		let reloaded = try XCTUnwrap(controller.makeTouchBar())
		reloaded.defaultItemIdentifiers = [esc, .flexibleSpace]
		controller.touchBar = reloaded
		XCTAssertFalse(controller.rowIsBlank)
	}

}
