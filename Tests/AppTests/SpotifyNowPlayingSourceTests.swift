//
//  SpotifyNowPlayingSourceTests.swift
//  AppTests
//
//  The source gets a fake Spotify, its own queue, RowActivity and notification
//  centres, so nothing reaches Spotify, the system centres or real time.
//

import Combine
import XCTest
@testable import TouchbarCustomizations

/// A scripted Spotify. Called on the source's queue; read on main after `settle()`.
final class FakeSpotifyScripting: SpotifyScripting {
	private let lock = NSLock()
	private var _running = true
	private var _result: Result<NowPlayingState, Error> = .success(.stopped)
	private var _reads = 0
	private var _commands: [SpotifyCommand] = []
	/// When set, `readState` waits for it: a Spotify that never answers.
	var gate: DispatchSemaphore?

	var running: Bool {
		get { lock.withLock { _running } }
		set { lock.withLock { _running = newValue } }
	}
	var result: Result<NowPlayingState, Error> {
		get { lock.withLock { _result } }
		set { lock.withLock { _result = newValue } }
	}
	var reads: Int { lock.withLock { _reads } }
	var commands: [SpotifyCommand] { lock.withLock { _commands } }

	func isRunning() -> Bool {
		return running
	}

	func readState() throws -> NowPlayingState {
		lock.withLock { _reads += 1 }
		gate?.wait()
		return try result.get()
	}

	func send(_ command: SpotifyCommand) throws {
		lock.withLock { _commands.append(command) }
	}
}

final class SpotifyNowPlayingSourceTests: XCTestCase {

	private var scripting: FakeSpotifyScripting!
	private var queue: DispatchQueue!
	private var activity: RowActivity!
	private var center: NotificationCenter!
	private var distributed: NotificationCenter!
	private var workspace: NotificationCenter!
	private var now = Date(timeIntervalSinceReferenceDate: 1000)
	private var uptime: TimeInterval = 100

	override func setUp() {
		super.setUp()
		scripting = FakeSpotifyScripting()
		queue = DispatchQueue(label: "test.spotify")
		activity = RowActivity(notificationCenter: NotificationCenter())
		center = NotificationCenter()
		distributed = NotificationCenter()
		workspace = NotificationCenter()
		setActive(true)
	}

	private func makeSource() -> SpotifyNowPlayingSource {
		return SpotifyNowPlayingSource(scripting: scripting, queue: queue, activity: activity,
									   notificationCenter: center, distributedCenter: distributed,
									   workspaceCenter: workspace,
									   now: { [unowned self] in self.now },
									   uptime: { [unowned self] in self.uptime })
	}

	private func setActive(_ active: Bool) {
		activity.update(rowVisible: active, locked: false, screensAsleep: false, touchBarAvailable: true)
	}

	/// Waits for the queue, then for the results it handed to main.
	private func settle() {
		queue.sync {}
		let done = expectation(description: "main drained")
		DispatchQueue.main.async { done.fulfill() }
		wait(for: [done], timeout: 2)
	}

	private func postPlayback() {
		distributed.post(name: SpotifyNowPlayingSource.playbackNotification, object: nil)
	}

	private func track(_ id: String = "spotify:track:a", position: TimeInterval = 10, duration: TimeInterval = 200) -> NowPlayingTrack {
		return NowPlayingTrack(id: id, title: "Song", artist: "Artist", album: "Album",
							   artworkURL: nil, duration: duration, position: position)
	}

	// MARK: Lifecycle

	func testDoesNotQueryWhenSpotifyIsNotRunning() {
		scripting.running = false
		let source = makeSource()
		source.start()
		postPlayback()
		settle()
		XCTAssertEqual(scripting.reads, 0)
		XCTAssertEqual(source.state, .unavailable)
	}

	func testNothingHappensBeforeStart() {
		let source = makeSource()
		postPlayback()
		workspace.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil)
		settle()
		XCTAssertEqual(scripting.reads, 0)
		XCTAssertEqual(source.systemObserverCount, 0)
		XCTAssertFalse(source.isStarted)
		XCTAssertEqual(source.state, .unavailable)
	}

	func testStopRemovesObservers() {
		let source = makeSource()
		source.start()
		XCTAssertGreaterThan(source.systemObserverCount, 0)
		settle()
		let reads = scripting.reads
		source.stop()
		XCTAssertEqual(source.systemObserverCount, 0)
		XCTAssertFalse(source.isStarted)
		postPlayback()
		setActive(false)
		setActive(true)
		settle()
		XCTAssertEqual(scripting.reads, reads)
	}

	func testPausesWhileRowInactive() {
		setActive(false)
		let source = makeSource()
		source.start()
		postPlayback()
		settle()
		XCTAssertEqual(scripting.reads, 0)
		XCTAssertEqual(source.systemObserverCount, 0)
		setActive(true)
		settle()
		XCTAssertEqual(scripting.reads, 1, "resumes with one refresh")
		postPlayback()
		settle()
		XCTAssertEqual(scripting.reads, 2)
		setActive(false)
		postPlayback()
		settle()
		XCTAssertEqual(scripting.reads, 2)
	}

	func testRefreshesOnSpotifyLaunchAndQuit() {
		let source = makeSource()
		source.start()
		settle()
		let reads = scripting.reads
		let other = NSRunningApplication.current
		workspace.post(name: NSWorkspace.didLaunchApplicationNotification, object: nil,
					   userInfo: [NSWorkspace.applicationUserInfoKey: other])
		settle()
		XCTAssertEqual(scripting.reads, reads, "another app launching is ignored")
		XCTAssertTrue(SpotifyNowPlayingSource.isSpotify(bundleIdentifier: "com.spotify.client"))
		XCTAssertFalse(SpotifyNowPlayingSource.isSpotify(bundleIdentifier: other.bundleIdentifier))
		scripting.running = false
		source.spotifyDidLaunchOrQuit()
		settle()
		XCTAssertEqual(source.state, .unavailable)
	}

	// MARK: States

	func testPlayingStatePublished() {
		scripting.result = .success(.playing(track()))
		let source = makeSource()
		var seen: [NowPlayingState] = []
		let token = source.observe { seen.append($0) }
		settle()
		XCTAssertEqual(source.state, .playing(track()))
		XCTAssertEqual(seen.last, .playing(track()))
		XCTAssertTrue(source.isStarted, "the first observer starts the source")
		token.cancel()
		XCTAssertFalse(source.isStarted, "the last observer stops it")
	}

	func testPermissionDeniedShowsAllowState() {
		scripting.result = .failure(NSError(domain: NSOSStatusErrorDomain, code: -1743))
		let source = makeSource()
		source.start()
		settle()
		XCTAssertEqual(source.state, .notPermitted)
		XCTAssertEqual(scripting.reads, 1)
		settle()
		XCTAssertEqual(scripting.reads, 1, "no retry loop")
		postPlayback()
		settle()
		XCTAssertEqual(scripting.reads, 2, "the next notification tries again")
	}

	func testTimeoutKeepsPreviousState() {
		scripting.result = .success(.paused(track()))
		let source = makeSource()
		source.start()
		settle()
		scripting.result = .failure(NSError(domain: NSOSStatusErrorDomain, code: -1712))
		postPlayback()
		settle()
		XCTAssertEqual(source.state, .paused(track()))
	}

	/// A Spotify that never answers blocks only the source's queue.
	func testScriptTimesOut() {
		scripting.result = .success(.playing(track()))
		let gate = DispatchSemaphore(value: 0)
		scripting.gate = gate
		let source = makeSource()
		let started = Date()
		source.start()
		postPlayback()
		XCTAssertLessThan(Date().timeIntervalSince(started), 0.5, "main is never blocked")
		let mainRuns = expectation(description: "main still runs")
		DispatchQueue.main.async { mainRuns.fulfill() }
		wait(for: [mainRuns], timeout: 1)
		XCTAssertEqual(source.state, .unavailable)
		gate.signal()
		gate.signal()
		settle()
	}

	func testCommandsGoThroughTheQueue() {
		scripting.result = .success(.playing(track()))
		let source = makeSource()
		source.start()
		settle()
		source.send(.next)
		settle()
		XCTAssertEqual(scripting.commands, [.next])
		scripting.running = false
		source.send(.playPause)
		settle()
		XCTAssertEqual(scripting.commands, [.next], "never sent to a Spotify that isn't running")
	}

	// MARK: Notifications

	func testIsPlayingInUserInfo() {
		scripting.result = .success(.playing(track()))
		var order: [String] = []
		var playing: [Bool] = []
		let stateToken = center.addObserver(forName: .nowPlayingStateDidChange, object: nil, queue: nil) { note in
			order.append("state")
			if let value = note.userInfo?["isPlaying"] as? Bool {
				playing.append(value)
			}
			XCTAssertNotNil(note.userInfo?["state"] as? NowPlayingState)
		}
		let trackToken = center.addObserver(forName: .nowPlayingTrackDidChange, object: nil, queue: nil) { note in
			order.append("track")
			XCTAssertEqual(note.object as? NowPlayingTrack, self.track())
		}
		defer {
			center.removeObserver(stateToken)
			center.removeObserver(trackToken)
		}
		let source = makeSource()
		source.start()
		settle()
		XCTAssertEqual(playing, [true])
		XCTAssertEqual(order, ["state", "track"], "the state goes first, or the buddy's hop is lost")
		scripting.result = .success(.paused(track()))
		postPlayback()
		settle()
		XCTAssertEqual(playing, [true, false])
	}

	func testTrackChangePostedOncePerTrack() {
		var changes = 0
		let token = center.addObserver(forName: .nowPlayingTrackDidChange, object: nil, queue: nil) { _ in changes += 1 }
		defer { center.removeObserver(token) }
		scripting.result = .success(.playing(track("a")))
		let source = makeSource()
		source.start()
		settle()
		XCTAssertEqual(changes, 1)
		uptime += 5
		scripting.result = .success(.paused(track("a", position: 30)))
		postPlayback()
		settle()
		XCTAssertEqual(changes, 1, "pause or seek is not a track change")
		uptime += 5
		scripting.result = .success(.playing(track("b")))
		postPlayback()
		settle()
		XCTAssertEqual(changes, 2)
	}

	func testFirstTrackCountsAsChange() {
		var tracks: [NowPlayingTrack] = []
		let token = center.addObserver(forName: .nowPlayingTrackDidChange, object: nil, queue: nil) { note in
			if let track = note.object as? NowPlayingTrack {
				tracks.append(track)
			}
		}
		defer { center.removeObserver(token) }
		scripting.result = .success(.stopped)
		let source = makeSource()
		source.start()
		settle()
		XCTAssertTrue(tracks.isEmpty)
		scripting.result = .success(.playing(track("first")))
		postPlayback()
		settle()
		XCTAssertEqual(tracks.map(\.id), ["first"])
	}

	/// Notifications that arrive while a read waits on the queue share one read.
	func testRefreshesAreCoalesced() {
		scripting.result = .success(.playing(track()))
		let gate = DispatchSemaphore(value: 0)
		scripting.gate = gate
		let source = makeSource()
		source.start()
		// The first read is now blocked inside Spotify.
		let started = expectation(description: "first read running")
		DispatchQueue.global().async {
			while self.scripting.reads == 0 { usleep(1000) }
			started.fulfill()
		}
		wait(for: [started], timeout: 2)
		for _ in 0..<5 {
			postPlayback()
		}
		scripting.gate = nil
		gate.signal()
		settle()
		settle()
		XCTAssertEqual(scripting.reads, 2, "the blocked read plus one for the burst")
		postPlayback()
		settle()
		XCTAssertEqual(scripting.reads, 3)
	}

	/// A stop and start while the first read still waits on the queue: the old read is
	/// dropped for its generation, so the new start must get a read of its own.
	func testQuickStopAndStartStillReads() {
		scripting.result = .success(.playing(track()))
		let plug = DispatchSemaphore(value: 0)
		queue.async { plug.wait() }
		let source = makeSource()
		source.start()
		source.stop()
		source.start()
		plug.signal()
		settle()
		settle()
		XCTAssertEqual(source.state, .playing(track()))
		XCTAssertEqual(scripting.reads, 2, "the dropped read and the new start's own")
	}

	/// A seek or a re-read moves only the position: no state notification for that.
	func testStateNotificationIgnoresPositionOnlyChanges() {
		var posts: [Bool] = []
		let token = center.addObserver(forName: .nowPlayingStateDidChange, object: nil, queue: nil) { note in
			posts.append(note.userInfo?["isPlaying"] as? Bool ?? false)
		}
		defer { center.removeObserver(token) }
		scripting.result = .success(.playing(track(position: 10)))
		let source = makeSource()
		var seen: [NowPlayingState] = []
		let observer = source.observe { seen.append($0) }
		defer { observer.cancel() }
		settle()
		XCTAssertEqual(posts, [true])
		scripting.result = .success(.playing(track(position: 90)))
		postPlayback()
		settle()
		XCTAssertEqual(posts, [true], "position only")
		XCTAssertEqual(seen.last, .playing(track(position: 90)), "the widget still gets the new position")
		scripting.result = .success(.paused(track(position: 90)))
		postPlayback()
		settle()
		XCTAssertEqual(posts, [true, false])
		scripting.result = .success(.paused(track("b", position: 0)))
		uptime += 5
		postPlayback()
		settle()
		XCTAssertEqual(posts, [true, false, false], "a new track is posted even when isPlaying stays")
	}

	// MARK: Progress

	func testPositionExtrapolatesWhilePlayingAndClamps() {
		scripting.result = .success(.playing(track(position: 10, duration: 200)))
		let source = makeSource()
		source.start()
		settle()
		let read = source.readAt
		XCTAssertEqual(source.position(at: read), 10)
		XCTAssertEqual(source.position(at: read.addingTimeInterval(5)), 15)
		XCTAssertEqual(source.position(at: read.addingTimeInterval(500)), 200)
		XCTAssertEqual(source.position(at: read.addingTimeInterval(-50)), 0)

		scripting.result = .success(.paused(track(position: 42, duration: 200)))
		postPlayback()
		settle()
		XCTAssertEqual(source.position(at: source.readAt.addingTimeInterval(30)), 42, "paused does not advance")

		scripting.result = .success(.playing(track(position: 5, duration: 0)))
		postPlayback()
		settle()
		XCTAssertEqual(source.position(at: source.readAt.addingTimeInterval(30)), 0)
	}

}
