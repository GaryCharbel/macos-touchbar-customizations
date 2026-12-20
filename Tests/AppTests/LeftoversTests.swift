//
//  LeftoversTests.swift
//  AppTests
//
//  Runtime guards: the saved-layout key, the reload notification name and the bundle id.
//  Source scans (Pock module names, log prefixes, dead helpers, unused localisation keys)
//  live in scripts/check.sh; app tests never read repo files from disk.
//

import XCTest
@testable import TouchbarCustomizations

final class LeftoversTests: XCTestCase {

	func testRowLayoutKeyUnchanged() {
		// Gary's saved row layout lives under this raw value; renaming it would reset his row.
		XCTAssertEqual(NSTouchBar.CustomizationIdentifier.row, "PockTouchBarController")
	}

	func testReloadNotificationName() {
		XCTAssertEqual(Notification.Name.shouldReloadRow.rawValue, "shouldReloadRow")
	}

	func testBundleIdUnchanged() {
		XCTAssertEqual(Bundle.main.bundleIdentifier, "com.garycharbel.touchbar-customizations")
	}
}
