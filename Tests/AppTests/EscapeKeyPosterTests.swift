//
//  EscapeKeyPosterTests.swift
//  AppTests
//
//  The Esc key press goes through a poster seam: these tests use a recording fake and
//  never post a real event or ask macOS for access.
//

import XCTest
import CoreGraphics
@testable import TouchbarCustomizations

private final class RecordingEventPoster: EventPosting {

	var granted: Bool
	private(set) var requestCount = 0
	private(set) var posts: [(keyCode: CGKeyCode, keyDown: Bool)] = []

	init(granted: Bool) {
		self.granted = granted
	}

	func preflight() -> Bool {
		return granted
	}

	func requestAccess() {
		requestCount += 1
	}

	func post(keyCode: CGKeyCode, keyDown: Bool) {
		posts.append((keyCode, keyDown))
	}

}

final class EscapeKeyPosterTests: XCTestCase {

	func testSendPostsDownThenUp() {
		let fake = RecordingEventPoster(granted: true)
		EscapeKeyPoster(poster: fake).send()
		XCTAssertEqual(fake.posts.map(\.keyCode), [0x35, 0x35])
		XCTAssertEqual(fake.posts.map(\.keyDown), [true, false])
		XCTAssertEqual(fake.requestCount, 0)
	}

	func testNoAccessRequestsOnceAndDoesNotPost() {
		let fake = RecordingEventPoster(granted: false)
		let poster = EscapeKeyPoster(poster: fake)
		poster.send()
		poster.send()
		XCTAssertEqual(fake.requestCount, 1)
		XCTAssertTrue(fake.posts.isEmpty)
	}

	func testGrantWorksWithoutRelaunch() {
		let fake = RecordingEventPoster(granted: false)
		let poster = EscapeKeyPoster(poster: fake)
		poster.send()
		XCTAssertTrue(fake.posts.isEmpty)
		fake.granted = true
		poster.send()
		XCTAssertEqual(fake.posts.map(\.keyCode), [0x35, 0x35])
		XCTAssertEqual(fake.posts.map(\.keyDown), [true, false])
		XCTAssertEqual(fake.requestCount, 1)
	}

	/// Under XCTest the default poster is the inert one: no real Escape, no access prompt.
	func testDefaultPosterIsInertUnderTests() {
		XCTAssertTrue(EscapeKeyPoster.defaultPoster is InertEventPoster)
		XCTAssertFalse(EscapeKeyPoster.defaultPoster.preflight())
		EscapeKeyPoster().send()
	}

}
