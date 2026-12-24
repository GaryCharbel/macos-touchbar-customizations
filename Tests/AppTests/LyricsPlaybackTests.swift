//
//  LyricsPlaybackTests.swift
//  Touchbar Customizations
//

import Combine
import XCTest
@testable import TouchbarCustomizations

/// A source whose position is set by hand; counts the re-reads asked for.
final class LyricsFakeSource: NowPlayingSourcing {
	var state: NowPlayingState = .unavailable
	var readAt = Date(timeIntervalSinceReferenceDate: 1000)
	private(set) var refreshCount = 0
	private var handlers: [Int: (NowPlayingState) -> Void] = [:]
	private var nextID = 0
	var observerCount: Int { handlers.count }

	func position(at date: Date) -> TimeInterval {
		switch state {
		case .playing(let track):
			return track.position + date.timeIntervalSince(readAt)
		case .paused(let track):
			return track.position
		default:
			return 0
		}
	}

	func observe(_ handler: @escaping (NowPlayingState) -> Void) -> AnyCancellable {
		let id = nextID
		nextID += 1
		handlers[id] = handler
		return AnyCancellable { [weak self] in
			self?.handlers[id] = nil
		}
	}

	func send(_ command: SpotifyCommand) {}

	func refreshNow() {
		refreshCount += 1
	}

	/// Sets the state as read at `readAt`, and tells the observers.
	func set(_ state: NowPlayingState, readAt: Date) {
		self.state = state
		self.readAt = readAt
		handlers.values.forEach { $0(state) }
	}
}

final class LyricsPlaybackTests: XCTestCase {

	private let base = Date(timeIntervalSinceReferenceDate: 1000)
	private var source: LyricsFakeSource!
	private var scheduler: FakeBuddyScheduler!
	private var lines: [Int?] = []
	private var ends = 0
	private var playback: LyricsPlayback!

	// Made-up lines only.
	private let lyrics = Lyrics(lines: [
		LyricLine(time: 5, text: "the kettle sings at dawn"),
		LyricLine(time: 10, text: "a paper boat sails by"),
		LyricLine(time: 20, text: "and the lamps go out")
	])

	override func setUp() {
		super.setUp()
		source = LyricsFakeSource()
		scheduler = FakeBuddyScheduler()
		lines = []
		ends = 0
	}

	override func tearDown() {
		playback?.stop()
		playback = nil
		super.tearDown()
	}

	private func track(_ id: String = "a", at position: TimeInterval) -> NowPlayingTrack {
		return NowPlayingTrack(id: "spotify:track:" + id, title: "Song " + id, artist: "Nobody", album: "Nowhere",
							   artworkURL: nil, duration: 180, position: position)
	}

	/// The time the fake scheduler has reached, as a date.
	private var now: Date { base.addingTimeInterval(scheduler.now()) }

	private func start(at position: TimeInterval = 12) {
		source.state = .playing(track(at: position))
		source.readAt = base
		let scheduler = self.scheduler!
		let base = self.base
		playback = LyricsPlayback(lyrics: lyrics, trackIdentity: TrackChangeDetector.identity(of: track(at: 0)),
								  source: source, scheduler: scheduler,
								  onLine: { [unowned self] in self.lines.append($0) },
								  onEnd: { [unowned self] in self.ends += 1 },
								  now: { base.addingTimeInterval(scheduler.now()) })
		playback.start()
	}

	func testStartShowsLineForPosition() {
		start(at: 12)
		XCTAssertEqual(lines, [1])
	}

	func testWakesAtNextLine() {
		start(at: 12)
		XCTAssertTrue(scheduler.pendingDelays.contains(8000), "\(scheduler.pendingDelays)")
		XCTAssertTrue(playback.hasPendingLineWake)
		scheduler.advance(to: 8000)
		XCTAssertEqual(lines, [1, 2])
	}

	func testSeekResyncsWithinTwoSeconds() {
		start(at: 12)
		XCTAssertTrue(scheduler.pendingDelays.contains(2000), "\(scheduler.pendingDelays)")
		// Spotify was sent back to 4 s and said nothing.
		source.state = .playing(track(at: 4))
		source.readAt = base.addingTimeInterval(2)
		scheduler.advance(to: 2000)
		XCTAssertEqual(lines, [1, nil])
		XCTAssertEqual(source.refreshCount, 1)
		// The next wake is the first line, at 5 s.
		XCTAssertTrue(scheduler.pendingDelays.contains(1000), "\(scheduler.pendingDelays)")
		// The re-read keeps going every 2 s.
		XCTAssertTrue(scheduler.pendingDelays.contains(2000), "\(scheduler.pendingDelays)")
	}

	func testPauseFreezesAndResumeContinues() {
		start(at: 12)
		scheduler.advance(to: 1000)
		source.set(.paused(track(at: 13)), readAt: now)
		playback.handle(source.state, lyricsForNewTrack: nil)
		XCTAssertFalse(playback.hasPendingLineWake)
		scheduler.advance(to: 30_000)
		XCTAssertEqual(lines, [1])
		source.set(.playing(track(at: 21)), readAt: now)
		playback.handle(source.state, lyricsForNewTrack: nil)
		XCTAssertEqual(lines, [1, 2])
		XCTAssertEqual(ends, 0)
	}

	func testTrackChangeWithoutLyricsPops() {
		start(at: 12)
		source.set(.playing(track("b", at: 0)), readAt: now)
		playback.handle(source.state, lyricsForNewTrack: .some(nil))
		XCTAssertEqual(ends, 1)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testTrackChangeWithLyricsSwapsLines() {
		start(at: 12)
		let next = Lyrics(lines: [LyricLine(time: 1, text: "rain on the window"),
								  LyricLine(time: 3, text: "tea gone cold")])
		source.set(.playing(track("b", at: 2)), readAt: now)
		playback.handle(source.state, lyricsForNewTrack: .some(next))
		XCTAssertEqual(lines, [1, 0])
		XCTAssertTrue(scheduler.pendingDelays.contains(1000), "\(scheduler.pendingDelays)")
		scheduler.advance(by: 1000)
		XCTAssertEqual(lines, [1, 0, 1])
		// The same track again is not a change.
		playback.handle(source.state, lyricsForNewTrack: .some(nil))
		XCTAssertEqual(ends, 0)
	}

	func testStopPops() {
		for state in [NowPlayingState.stopped, .unavailable, .notPermitted] {
			ends = 0
			start(at: 12)
			playback.handle(state, lyricsForNewTrack: nil)
			XCTAssertEqual(ends, 1, "\(state)")
			XCTAssertEqual(scheduler.pendingCount, 0, "\(state)")
			// Only once.
			playback.handle(state, lyricsForNewTrack: nil)
			XCTAssertEqual(ends, 1, "\(state)")
		}
	}

	func testStopCancelsTimers() {
		start(at: 12)
		XCTAssertGreaterThan(scheduler.pendingCount, 0)
		playback.stop()
		XCTAssertEqual(scheduler.pendingCount, 0)
		scheduler.advance(by: 60_000)
		XCTAssertEqual(lines, [1])
		XCTAssertEqual(source.refreshCount, 0)
	}

}
