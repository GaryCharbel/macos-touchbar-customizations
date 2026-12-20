//
//  RowActivityTests.swift
//  AppTests
//

import XCTest
@testable import TouchbarCustomizations

final class RowActivityTests: XCTestCase {

	func testInactiveWhenLockedOrAsleepOrHidden() {
		let center = NotificationCenter()
		let activity = RowActivity(notificationCenter: center)
		var posts = 0
		let token = center.addObserver(forName: .rowActivityDidChange, object: activity, queue: nil) { _ in posts += 1 }
		defer { center.removeObserver(token) }

		XCTAssertFalse(activity.isActive, "starts inactive")

		func clear() {
			activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: true)
		}
		clear()
		XCTAssertTrue(activity.isActive)
		XCTAssertEqual(posts, 1)

		clear()
		XCTAssertEqual(posts, 1, "no change, no notification")

		let blocked: [(String, () -> Void)] = [
			("hidden", { activity.update(rowVisible: false, locked: false, screensAsleep: false, touchBarAvailable: true) }),
			("locked", { activity.update(rowVisible: true, locked: true, screensAsleep: false, touchBarAvailable: true) }),
			("asleep", { activity.update(rowVisible: true, locked: false, screensAsleep: true, touchBarAvailable: true) }),
			("no Touch Bar", { activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: false) })
		]
		for (name, block) in blocked {
			let before = posts
			block()
			XCTAssertFalse(activity.isActive, name)
			XCTAssertEqual(posts, before + 1, name)
			block()
			XCTAssertEqual(posts, before + 1, "\(name): no change, no notification")
			clear()
			XCTAssertTrue(activity.isActive, name)
			XCTAssertEqual(posts, before + 2, name)
		}
	}

	/// Each instance posts with itself as the object, so a test instance never reaches `.shared`'s observers.
	func testPostsWithItselfAsObject() {
		let center = NotificationCenter()
		let activity = RowActivity(notificationCenter: center)
		let other = RowActivity(notificationCenter: center)
		var seen: [AnyObject?] = []
		let token = center.addObserver(forName: .rowActivityDidChange, object: nil, queue: nil) { seen.append($0.object as AnyObject?) }
		defer { center.removeObserver(token) }
		activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: true)
		XCTAssertEqual(seen.count, 1)
		XCTAssertTrue(seen.first.flatMap { $0 } === activity)
		XCTAssertFalse(other.isActive)
	}

}
