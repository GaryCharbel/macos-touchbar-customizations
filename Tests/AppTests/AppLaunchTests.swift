//
//  AppLaunchTests.swift
//  AppTests
//

import XCTest
@testable import TouchbarCustomizations

final class AppLaunchTests: XCTestCase {

	/// The test host launches the app, but under XCTest nothing may be presented
	/// on the Touch Bar (CI machines have none).
	func testHostLaunchesWithoutPresentingTouchBar() {
		XCTAssertTrue(AppDelegate.isRunningTests)
		XCTAssertNil(AppController.shared.rowController)
	}

}
