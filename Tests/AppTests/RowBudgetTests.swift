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
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: []), 861 + 74 + 8)  // Battery counts (was 861)
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true, disabled: []), 717 + 24 + 8)  // was 717
		// Esc (60) and Buddy (60) off: their widths and one gap each go.
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true,
													disabled: [id("esc"), id("buddy")]), 749 - 60 - 8 - 60 - 8)
		// The clock (135) off.
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true,
													disabled: [id("clock")]), 749 - 135 - 8)
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 0, coversOn: false,
													disabled: [id("esc"), id("buddy"), id("clock"), id("now-playing")]), 24)  // the Battery alone (was 0)
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 0, coversOn: false,
													disabled: [id("esc"), id("buddy"), id("clock"), id("now-playing"), id("battery")]), 0)
	}

	func testVolumeStyleTable() {
		let rows: [(LayoutStyle, Int, Bool, CGFloat, VolumeStyle)] = [
			// With the Battery on the row every total grew by 82 pt (74 + 8) in full width and
			// 32 pt (24 + 8) next to the Control Strip. Old values in the comments.
			(.fullWidth, 6, true, 943, .wide),            // 861, .wide
			(.fullWidth, 8, true, 965, .narrow),          // 933, .wide (icon-only battery: +32)
			(.fullWidth, 9, true, 1001, .glyphOnly),      // 969, .narrow
			(.withControlStrip, 6, false, 713, .glyphOnly), // 681, .narrow
			(.withControlStrip, 6, true, 749, .glyphOnly),  // 717, .glyphOnly
			(.withControlStrip, 5, true, 713, .glyphOnly),  // 681, .narrow
			// The brief's table had 753 (a 116 pt text window); since the text-window follow-up
			// the window is 100 pt with 8+ apps, covers on or off: Now Playing 170 pt.
			(.withControlStrip, 8, false, 769, .glyphOnly),  // 737
			(.withControlStrip, 8, true, 805, .glyphOnly)    // 773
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
		// With the Battery as the icon alone (the percentage would not leave Volume a bar):
		// 861 + 8 + 84 + 32 = 985 (was 953); the wide bar no longer fits, narrow does.
		XCTAssertEqual(full6, 953 + 8 + 24)
		XCTAssertEqual(full6 + RowBudget.itemGap + VolumeStyle.wide.width, 1117)  // was 1085
		XCTAssertEqual(RowBudget.volumeStyle(layout: .fullWidth, widthWithoutVolume: full6), .narrow)  // was .wide
		let full7 = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 7, coversOn: true, disabled: [],
												  onRow: gary, discordInstalled: installed)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .fullWidth, widthWithoutVolume: full7), .glyphOnly)
		// Next to the Control Strip the speaker alone; NSTouchBar then sheds Buddy, not RowBudget.
		let strip6 = RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true, disabled: [],
												   onRow: gary, discordInstalled: installed)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .withControlStrip, widthWithoutVolume: strip6), .glyphOnly)
		// A fresh install (no saved row), Discord not on the row, not installed, or turned off: no room.
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
													onRow: nil, discordInstalled: installed), 943)  // was 861
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
													onRow: defaultRow, discordInstalled: installed), 943)  // was 861
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
													onRow: gary, discordInstalled: { false }), 943)  // was 861
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true,
													disabled: [BuiltInWidgets.discordIdentifier], onRow: gary,
													discordInstalled: installed), 943)  // was 861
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
		// With the icon-only Battery 32 pt more (was 1083 and .wide): the wide bar no longer fits.
		XCTAssertEqual(full6, 861 + 8 + 84 + 106 - 108 + 32)
		XCTAssertEqual(full6 + RowBudget.itemGap + VolumeStyle.wide.width, 1115)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .fullWidth, widthWithoutVolume: full6), .narrow)
		let strip = RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true, disabled: [],
												 onRow: gary, discordInstalled: { true }, voiceStatusOn: true)
		XCTAssertEqual(strip, RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true,
														   disabled: [], onRow: gary, discordInstalled: { true }))
		// Discord not on the row: only Now Playing's shorter window counts.
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
													onRow: defaultRow, discordInstalled: { true }, voiceStatusOn: true), 943 - 108)  // was 861 - 108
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
													disabled: [], onRow: nil), 749)  // the default row now has the Battery (was 717)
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


	func testBatteryCountsInFullWidth() {
		// A roomy row: no Discord, 6 apps. The percentage fits, so the battery is 74 + 8.
		let without = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
												   hasBattery: { false })
		let with = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [])
		XCTAssertEqual(without, 861)
		XCTAssertEqual(with - without, 74 + 8)
		XCTAssertEqual(RowBudget.batteryWidth(showsPercent: true), 74)
		XCTAssertEqual(RowBudget.batteryWidth(showsPercent: false), 24)
	}

	/// Gary's row: full width, Discord, 6 apps. The percentage would leave Volume less than
	/// narrow, so the Battery is the icon alone and Volume keeps a bar.
	func testGarysRowShowsTheIconOnly() {
		let defaultRow = Set(BuiltInWidgets.defaultRow(registered: BuiltInWidgets.all.map(\.bundleIdentifier),
													   disabled: []).map(\.rawValue))
		let gary = defaultRow.union([BuiltInWidgets.discordIdentifier])
		let base = RowBudget.widthWithoutVolumeAndBattery(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
														  onRow: gary, discordInstalled: { true })
		XCTAssertEqual(base, 953)
		XCTAssertFalse(RowBudget.batteryShowsPercent(layout: .fullWidth, widthWithoutBattery: base))
		XCTAssertEqual(RowBudget.batteryWidth(layout: .fullWidth, widthWithoutBattery: base), 24)
		let total = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
												 onRow: gary, discordInstalled: { true })
		XCTAssertEqual(total, 985)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .fullWidth, widthWithoutVolume: total), .narrow)
	}

	func testRoomyRowShowsThePercentAndKeepsTheWideBar() {
		let base = RowBudget.widthWithoutVolumeAndBattery(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [])
		XCTAssertTrue(RowBudget.batteryShowsPercent(layout: .fullWidth, widthWithoutBattery: base))
		let total = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [])
		XCTAssertEqual(total, 943)
		XCTAssertEqual(RowBudget.volumeStyle(layout: .fullWidth, widthWithoutVolume: total), .wide)
	}

	func testPercentRuleBoundary() {
		// base + 82 + 8 + narrow(92) <= 1085  ->  base <= 903.
		XCTAssertTrue(RowBudget.batteryShowsPercent(layout: .fullWidth, widthWithoutBattery: 903))
		XCTAssertFalse(RowBudget.batteryShowsPercent(layout: .fullWidth, widthWithoutBattery: 904))
	}

	func testControlStripIsAlwaysIconOnly() {
		XCTAssertFalse(RowBudget.batteryShowsPercent(layout: .withControlStrip, widthWithoutBattery: 0))
		XCTAssertEqual(RowBudget.batteryWidth(layout: .withControlStrip, widthWithoutBattery: 0), 24)
	}

	func testNoBatteryCountsZero() {
		let none = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true,
												disabled: [BuiltInWidgets.batteryIdentifier], hasBattery: { true })
		let absent = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
												  hasBattery: { false })
		XCTAssertEqual(none, absent)
	}

	func testBatteryNotCalledWhenOffTheRow() {
		var called = false
		_ = RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: [],
										 onRow: [BuiltInWidgets.escIdentifier], hasBattery: { called = true; return true })
		XCTAssertFalse(called)
	}
}
