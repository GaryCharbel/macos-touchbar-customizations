//
//  BuddyMoodTests.swift
//  AppTests
//
//  Which base mood the inputs give, and the away poll.
//

import XCTest
@testable import TouchbarCustomizations

final class BuddyMoodTests: XCTestCase {

	func testResolverPriority() {
		let table: [(BuddyInputs, BuddyMood)] = [
			(BuddyInputs(isAway: true, isMuted: false, isPlaying: true), .sleep),
			(BuddyInputs(isAway: true, isMuted: true, isPlaying: true), .sleep),
			(BuddyInputs(isAway: false, isMuted: true, isPlaying: true), .muted),
			(BuddyInputs(isAway: false, isMuted: true, isPlaying: false), .muted),
			(BuddyInputs(isAway: false, isMuted: false, isPlaying: true), .music),
			(BuddyInputs(isAway: false, isMuted: false, isPlaying: false), .idle)
		]
		for (inputs, mood) in table {
			XCTAssertEqual(BuddyMoodResolver.baseMood(inputs), mood, "\(inputs)")
		}
	}

	func testMoodOrderMatchesTheSheet() {
		XCTAssertEqual(BuddyMood.allCases.map(\.rawValue), ["idle", "blink", "music", "muted", "sleep", "happy"])
	}

	// MARK: Away source

	func testAwayPollsEvery30Seconds() {
		let scheduler = FakeBuddyScheduler()
		var idle: TimeInterval = 10
		let source = BuddyAwaySource(scheduler: scheduler, idleSeconds: { idle })
		var changes: [Bool] = []
		source.onChange = { changes.append($0) }

		XCTAssertEqual(scheduler.pendingCount, 0, "nothing polls before start()")
		source.start()
		XCTAssertFalse(source.isAway)
		XCTAssertEqual(scheduler.pendingDelays, [30_000])

		idle = 299
		scheduler.advance(by: 30_000)
		XCTAssertFalse(source.isAway)
		idle = 300
		scheduler.advance(by: 30_000)
		XCTAssertTrue(source.isAway, "5 minutes without input is away")
		idle = 2
		scheduler.advance(by: 30_000)
		XCTAssertFalse(source.isAway)
		XCTAssertEqual(changes, [true, false])
		XCTAssertEqual(scheduler.pendingDelays, [30_000])
	}

	func testAwayStopCancelsThePoll() {
		let scheduler = FakeBuddyScheduler()
		let source = BuddyAwaySource(scheduler: scheduler, idleSeconds: { 0 })
		source.start()
		source.stop()
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testAwayReadsAtStart() {
		let scheduler = FakeBuddyScheduler()
		let source = BuddyAwaySource(scheduler: scheduler, idleSeconds: { 900 })
		source.start()
		XCTAssertTrue(source.isAway)
	}

	func testInertAwaySourceNeverPolls() {
		let scheduler = FakeBuddyScheduler()
		let source = BuddyAwaySource(scheduler: scheduler, idleSeconds: nil)
		source.start()
		XCTAssertFalse(source.isAway)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

}
