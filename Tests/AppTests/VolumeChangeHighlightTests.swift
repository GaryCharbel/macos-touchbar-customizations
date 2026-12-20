//
//  VolumeChangeHighlightTests.swift
//  AppTests
//
//  Red only while the volume changes: during a drag and 1 s after, or 1 s after an
//  outside change. One one-shot timer, only during the tail.
//

import XCTest
@testable import TouchbarCustomizations

final class VolumeChangeHighlightTests: XCTestCase {

	private var scheduler: FakeBuddyScheduler!
	private var highlight: VolumeChangeHighlight!
	private var changes: [Bool] = []

	override func setUp() {
		super.setUp()
		scheduler = FakeBuddyScheduler()
		highlight = VolumeChangeHighlight(scheduler: scheduler)
		changes = []
		highlight.onChange = { [unowned self] in self.changes.append($0) }
	}

	func testRedDuringDragAndOneSecondAfter() {
		XCTAssertFalse(highlight.isRed)
		highlight.dragBegan()
		XCTAssertTrue(highlight.isRed)
		XCTAssertEqual(scheduler.pendingCount, 0, "no timer while the finger is down")
		scheduler.advance(by: 5000)
		XCTAssertTrue(highlight.isRed)
		highlight.dragEnded()
		scheduler.advance(by: 999)
		XCTAssertTrue(highlight.isRed)
		scheduler.advance(by: 1)
		XCTAssertFalse(highlight.isRed)
		XCTAssertEqual(changes, [true, false])
	}

	func testOutsideChangeIsRedForOneSecond() {
		highlight.valueChanged()
		XCTAssertTrue(highlight.isRed)
		XCTAssertEqual(scheduler.pendingDelays, [1000])
		scheduler.advance(by: 1000)
		XCTAssertFalse(highlight.isRed)
	}

	func testRepeatedChangesExtendTheTail() {
		highlight.valueChanged()
		scheduler.advance(by: 600)
		highlight.valueChanged()
		XCTAssertEqual(scheduler.pendingCount, 1, "one timer at a time")
		scheduler.advance(by: 600)
		XCTAssertTrue(highlight.isRed)
		scheduler.advance(by: 400)
		XCTAssertFalse(highlight.isRed)
		XCTAssertEqual(changes, [true, false])
	}

	func testValueChangesDuringDragDoNotStartATail() {
		highlight.dragBegan()
		highlight.valueChanged()
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertTrue(highlight.isRed)
	}

	func testNoTimerWhenIdle() {
		XCTAssertEqual(scheduler.pendingCount, 0)
		highlight.dragEnded()
		XCTAssertEqual(scheduler.pendingCount, 0, "an end without a drag starts nothing")
		XCTAssertFalse(highlight.isRed)
	}

	func testCancelClearsRed() {
		highlight.dragBegan()
		highlight.cancel()
		XCTAssertFalse(highlight.isRed)
		XCTAssertEqual(scheduler.pendingCount, 0)
		highlight.valueChanged()
		highlight.cancel()
		XCTAssertFalse(highlight.isRed)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

}
