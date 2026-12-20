//
//  DiscordVoiceStatusTests.swift
//  AppTests
//
//  The voice status model: which channel and speaker to show, the 1 s hold after a
//  speaker stops, and redraws coalesced to 10 a second. Virtual time; no session.
//

import XCTest
@testable import TouchbarCustomizations

final class DiscordVoiceStatusTests: XCTestCase {

	private var scheduler: FakeBuddyScheduler!
	private var status: DiscordVoiceStatus!
	private var changes = 0

	override func setUp() {
		super.setUp()
		scheduler = FakeBuddyScheduler()
		status = DiscordVoiceStatus(scheduler: scheduler)
		changes = 0
		status.onChange = { [unowned self] in self.changes += 1 }
	}

	private func join() {
		status.handle(.channel(id: "C1", name: "General", members: ["U1": "Gee", "U2": "Bob"]))
	}

	func testChannelShownWhenNobodySpeaks() {
		join()
		scheduler.advance(by: 200)
		XCTAssertEqual(status.channel, "General")
		XCTAssertNil(status.speaker)
		XCTAssertFalse(status.isSpeaking)
		XCTAssertEqual(status.accessibilityValue, "General")
	}

	func testSpeakerShownWhileSpeaking() {
		join()
		status.handle(.speakingStarted(userID: "U2"))
		scheduler.advance(by: 200)
		XCTAssertEqual(status.channel, "General")
		XCTAssertEqual(status.speaker, "Bob")
		XCTAssertTrue(status.isSpeaking)
		XCTAssertEqual(status.accessibilityValue, "General, Bob speaking")
		// The latest speaker shows; when they stop, the one still speaking returns.
		status.handle(.speakingStarted(userID: "U1"))
		scheduler.advance(by: 200)
		XCTAssertEqual(status.speaker, "Gee")
		status.handle(.speakingStopped(userID: "U1"))
		scheduler.advance(by: 200)
		XCTAssertEqual(status.speaker, "Bob")
	}

	func testSpeakerHeld1sAfterStop() {
		join()
		status.handle(.speakingStarted(userID: "U1"))
		scheduler.advance(by: 200)
		status.handle(.speakingStopped(userID: "U1"))
		scheduler.advance(by: 900)
		XCTAssertEqual(status.speaker, "Gee")
		XCTAssertFalse(status.isSpeaking)
		scheduler.advance(by: 200)
		XCTAssertNil(status.speaker)
		XCTAssertEqual(status.channel, "General")
		// Speaking again within the hold keeps the name without a gap.
		status.handle(.speakingStarted(userID: "U1"))
		status.handle(.speakingStopped(userID: "U1"))
		scheduler.advance(by: 500)
		status.handle(.speakingStarted(userID: "U1"))
		scheduler.advance(by: 800)
		XCTAssertEqual(status.speaker, "Gee")
		XCTAssertTrue(status.isSpeaking)
	}

	func testRedrawsCoalescedTo10Hz() {
		var times: [TimeInterval] = []
		status.onChange = { [unowned self] in times.append(self.scheduler.now()) }
		join()
		scheduler.advance(by: 100)
		times.removeAll()
		for index in 0..<50 {
			status.handle(index % 2 == 0 ? .speakingStarted(userID: "U1") : .speakingStopped(userID: "U1"))
			scheduler.advance(by: 20)
		}
		// 50 events over 1000 ms: redraws at least 100 ms apart, so 10 a second at most.
		XCTAssertGreaterThan(times.count, 0)
		XCTAssertLessThanOrEqual(times.count, 11)
		for (earlier, later) in zip(times, times.dropFirst()) {
			XCTAssertGreaterThanOrEqual(later - earlier, 0.1 - 1e-9)
		}
		scheduler.advance(by: 2000)
		XCTAssertEqual(status.speaker, nil)
	}

	func testUnknownSpeakerAndMembers() {
		join()
		status.handle(.memberUpdated(userID: "U3", name: "Cat"))
		status.handle(.speakingStarted(userID: "U3"))
		scheduler.advance(by: 200)
		XCTAssertEqual(status.speaker, "Cat")
		status.handle(.speakingStarted(userID: "U9"))
		scheduler.advance(by: 200)
		// Nobody known by that id: the known speaker stays.
		XCTAssertEqual(status.speaker, "Cat")
		status.handle(.memberLeft(userID: "U3"))
		scheduler.advance(by: 2000)
		XCTAssertNil(status.speaker)
	}

	func testLeavingClearsEverything() {
		join()
		status.handle(.speakingStarted(userID: "U1"))
		status.handle(.noChannel)
		scheduler.advance(by: 200)
		XCTAssertNil(status.channel)
		XCTAssertNil(status.speaker)
		XCTAssertFalse(status.isSpeaking)
		XCTAssertNil(status.accessibilityValue)
		join()
		status.clear()
		scheduler.advance(by: 200)
		XCTAssertNil(status.channel)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testSwitchDefaultIsOff() {
		_ = makeIsolatedDefaults(for: self)
		XCTAssertFalse(Preferences[.discordVoiceStatusEnabled] as Bool)
	}

}
