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

	func testLimits() {
		XCTAssertEqual(RowBudget.limit(.fullWidth), 1085)
		XCTAssertEqual(RowBudget.limit(.withControlStrip), 781)
	}

	func testWidthWithoutVolume() {
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .fullWidth, launcherApps: 6, coversOn: true, disabled: []), 861)
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true, disabled: []), 717)
		// Esc (64) and Buddy (60) off: their widths and one gap each go.
		XCTAssertEqual(RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 6, coversOn: true,
													disabled: [id("esc"), id("buddy")]), 717 - 64 - 8 - 60 - 8)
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
