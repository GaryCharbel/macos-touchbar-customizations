//
//  RowBudgetTests.swift
//  AppTests
//
//  Row widths per layout and the Volume style that fits.
//

import XCTest
@testable import TouchbarCustomizations

final class RowBudgetTests: XCTestCase {

	private func id(_ short: String) -> String {
		return BuiltInWidgets.identifier(short)
	}

	/// The budget's widths are the widgets' own.
	func testWidthsMatchTheWidgets() {
		XCTAssertEqual(RowBudget.escWidth, EscButton.size.width)
		XCTAssertEqual(RowBudget.escWidth, 60)
		XCTAssertEqual(RowBudget.clockWidth, PixelClockWidget.size.width)
		XCTAssertEqual(RowBudget.clockWidth, 135)
	}

	func testLimits() {
		XCTAssertEqual(RowBudget.limit(.fullWidth), 1085)
		XCTAssertEqual(RowBudget.limit(.withControlStrip), 781)
	}

	func testWidthWithoutVolume() {
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: []), 861)
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true, disabled: []), 717)
		// Esc (60) and Buddy (60) off: their widths and one gap each go.
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true,
													disabled: [id("esc"), id("buddy")]), 717 - 60 - 8 - 60 - 8)
		// The clock (135) off.
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true,
													disabled: [id("clock")]), 717 - 135 - 8)
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 0, coversOn: false,
													disabled: [id("esc"), id("buddy"), id("clock"), id("now-playing")]), 0)
	}

	func testVolumeStyleTable() {
		let rows: [(LayoutStyle, Int, Bool, CGFloat, VolumeStyle)] = [
			(.fullWidth, 6, true, 861, .wide),
			(.fullWidth, 8, true, 933, .wide),
			(.fullWidth, 9, true, 969, .narrow),
			(.withControlStrip, 6, false, 681, .narrow),
			(.withControlStrip, 6, true, 717, .glyphOnly),
			(.withControlStrip, 5, true, 681, .narrow),
			// The brief's table had 753 (a 116 pt text window); since the text-window follow-up
			// the window is 100 pt with 8+ apps, covers on or off: Now Playing 170 pt.
			(.withControlStrip, 8, false, 737, .glyphOnly),
			(.withControlStrip, 8, true, 773, .glyphOnly)
		]
		for (layout, apps, covers, width, style) in rows {
			let w = RowBudget.widthWithoutVolume(layout: layout, launcherApps: apps, coversOn: covers, disabled: [])
			XCTAssertEqual(w, width, "\(layout) \(apps) apps covers \(covers)")
			XCTAssertEqual(RowBudget.volumeStyle(layout: layout, widthWithoutVolume: w), style, "\(layout) \(apps) apps covers \(covers)")
		}
	}

	/// Discord counts at its in-call width (84 pt) plus a gap while it is in the saved row
	/// and installed; it is not in the default row.
	func testRowBudgetWithDiscord() {
		let defaultRow = Set(BuiltInWidgets.defaultRow(registered: BuiltInWidgets.all.map(\.bundleIdentifier),
													   disabled: []).map(\.rawValue))
		let gary = defaultRow.union([BuiltInWidgets.discordIdentifier])
		let installed = { true }
		let full6 = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
												  onRow: gary, discordInstalled: installed)
		XCTAssertEqual(full6, 861 + 8 + 84)
		XCTAssertEqual(full6 + RowBudget.itemGap + VolumeStyle.wide.width, 1085)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .fullWidth, widthWithoutVolume: full6), .wide)
		let full7 = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 7, coversOn: true, disabled: [],
												  onRow: gary, discordInstalled: installed)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .fullWidth, widthWithoutVolume: full7), .glyphOnly)
		// Next to the Control Strip the speaker alone; NSTouchBar then sheds Buddy, not RowBudget.
		let strip6 = RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true, disabled: [],
												   onRow: gary, discordInstalled: installed)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .withControlStrip, widthWithoutVolume: strip6), .glyphOnly)
		// A fresh install (no saved row), Discord not on the row, not installed, or turned off: no room.
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
													onRow: nil, discordInstalled: installed), 861)
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
													onRow: defaultRow, discordInstalled: installed), 861)
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
													onRow: gary, discordInstalled: { false }), 861)
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true,
													disabled: [BuiltInWidgets.discordIdentifier], onRow: gary,
													discordInstalled: installed), 861)
	}

	/// Voice status on: Discord is 190 pt and Now Playing's text window 152 pt in
	/// full width, so Gary's row with 6 apps and covers on is 1083 of 1085 pt, Volume wide.
	/// Next to the Control Strip the status is not shown and nothing changes.
	func testRowBudgetWithVoiceStatus() {
		XCTAssertEqual(RowBudget.discordVoiceStatusWidth, 190)
		let defaultRow = Set(BuiltInWidgets.defaultRow(registered: BuiltInWidgets.all.map(\.bundleIdentifier),
													   disabled: []).map(\.rawValue))
		let gary = defaultRow.union([BuiltInWidgets.discordIdentifier])
		let full6 = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
												  onRow: gary, discordInstalled: { true }, voiceStatusOn: true)
		XCTAssertEqual(full6, 861 + 8 + 84 + 106 - 108)
		XCTAssertEqual(full6 + RowBudget.itemGap + VolumeStyle.wide.width, 1083)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .fullWidth, widthWithoutVolume: full6), .wide)
		let strip = RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true, disabled: [],
												 onRow: gary, discordInstalled: { true }, voiceStatusOn: true)
		XCTAssertEqual(strip, RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true,
														   disabled: [], onRow: gary, discordInstalled: { true }))
		// Discord not on the row: only Now Playing's shorter window counts.
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
													onRow: defaultRow, discordInstalled: { true }, voiceStatusOn: true), 861 - 108)
	}

	func testDisabledNowPlayingFreesRoom() {
		let w = RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true, disabled: [id("now-playing")])
		XCTAssertEqual(RowBudget.volumeStyle(layout: .withControlStrip, widthWithoutVolume: w), .narrow)
	}

	/// Items removed with Customize are not on the row and take no room.
	func testItemsOffTheRowDoNotCount() {
		let withoutBuddy: Set<String> = [id("esc"), id("launcher"), "NSTouchBarItemIdentifierFlexibleSpace",
										 id("now-playing"), id("volume"), id("clock")]
		let w = RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true,
											 disabled: [], onRow: withoutBuddy)
		XCTAssertEqual(w, 717 - 60 - 8)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .withControlStrip, widthWithoutVolume: w), .narrow)
		// No saved row: every enabled widget is on it (the default row).
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true,
													disabled: [], onRow: nil), 717)
		// Turned off and removed: counted once (not at all).
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true,
													disabled: [id("buddy")], onRow: withoutBuddy), 717 - 60 - 8)
	}

	/// The row AppKit saves after Customize: `NSTouchBarConfig: <customization id>` › `CurrentItems`.
	func testSavedRow() {
		let store = InMemoryPreferences()
		let key = "NSTouchBarConfig: PockTouchBarController"
		XCTAssertEqual(RowBudget.savedRowKey, key)
		XCTAssertNil(RowBudget.savedRow(in: store), "a fresh install has no saved row")
		store.set(["CurrentItems": [id("esc"), "NSTouchBarItemIdentifierFlexibleSpace", id("clock")]], forKey: key)
		XCTAssertEqual(RowBudget.savedRow(in: store), [id("esc"), "NSTouchBarItemIdentifierFlexibleSpace", id("clock")])
		store.set(["CurrentItems": "not a list"], forKey: key)
		XCTAssertNil(RowBudget.savedRow(in: store))
		store.set("junk", forKey: key)
		XCTAssertNil(RowBudget.savedRow(in: store))
	}

	func testWideOnlyInFullWidth() {
		XCTAssertEqual(RowBudget.volumeStyle(layout: .withControlStrip, widthWithoutVolume: 0), .narrow)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .fullWidth, widthWithoutVolume: 0), .wide)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .fullWidth, widthWithoutVolume: 2000), .glyphOnly)
	}

}
