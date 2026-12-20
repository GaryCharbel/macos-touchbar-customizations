//
//  TrackChangeDetectorTests.swift
//  AppTests
//
//  A track change is a new identity, at most one per second.
//

import XCTest
@testable import TouchbarCustomizations

final class TrackChangeDetectorTests: XCTestCase {

	private func track(id: String, title: String = "Song", artist: String = "Artist", album: String = "Album") -> NowPlayingTrack {
		return NowPlayingTrack(id: id, title: title, artist: artist, album: album, artworkURL: nil, duration: 200, position: 0)
	}

	func testNewIdIsChange() {
		var detector = TrackChangeDetector()
		XCTAssertTrue(detector.observe(track(id: "spotify:track:a"), at: 10))
		XCTAssertTrue(detector.observe(track(id: "spotify:track:b"), at: 20))
	}

	func testSameIdIsNotChange() {
		var detector = TrackChangeDetector()
		XCTAssertTrue(detector.observe(track(id: "spotify:track:a"), at: 10))
		// The position or the title spelling may move; the id decides.
		XCTAssertFalse(detector.observe(track(id: "spotify:track:a", title: "Song (Live)"), at: 20))
		XCTAssertFalse(detector.observe(track(id: "spotify:track:a"), at: 300))
	}

	func testWithin1sIgnored() {
		var detector = TrackChangeDetector()
		XCTAssertTrue(detector.observe(track(id: "a"), at: 10))
		XCTAssertFalse(detector.observe(track(id: "b"), at: 10.5))
		// The track that settles is still reported once the second is over.
		XCTAssertTrue(detector.observe(track(id: "b"), at: 11.2))
		XCTAssertFalse(detector.observe(track(id: "b"), at: 12.5))
	}

	func testFallbackIdentityWithoutId() {
		var detector = TrackChangeDetector()
		XCTAssertTrue(detector.observe(track(id: "", title: "One"), at: 10))
		XCTAssertFalse(detector.observe(track(id: "", title: "One"), at: 20))
		XCTAssertTrue(detector.observe(track(id: "", title: "One", album: "Other"), at: 30))
		XCTAssertTrue(detector.observe(track(id: "", title: "Two", album: "Other"), at: 40))
	}

	/// Nothing playing is not a change; the next track after it is.
	func testNilThenTrackIsChange() {
		var detector = TrackChangeDetector()
		XCTAssertFalse(detector.observe(nil, at: 5))
		XCTAssertTrue(detector.observe(track(id: "a"), at: 10))
		XCTAssertFalse(detector.observe(nil, at: 20))
		XCTAssertTrue(detector.observe(track(id: "a"), at: 30))
	}

}
