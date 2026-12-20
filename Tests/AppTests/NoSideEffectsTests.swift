//
//  NoSideEffectsTests.swift
//  AppTests
//
//  Under XCTest the app controller must not register hot keys, write the system's
//  presentation mode, swizzle `NSFunctionRow` or listen for screen lock or sleep changes.
//

import XCTest
import PockKit
@testable import TouchbarCustomizations

final class NoSideEffectsTests: XCTestCase {

	func testHotKeyNotRegisteredUnderTests() {
		XCTAssertTrue(AppDelegate.isRunningTests)
		XCTAssertNil(AppController.shared.doubleCtrlHotKey)
	}

	/// Touching the shared controller must not write the presentation mode, register a lock
	/// observer or reach the system-modal calls.
	func testSharedControllerIsInertUnderTests() {
		let presenter = installRecordingPresenter()
		let before = TouchBarHelper.currentPresentationMode
		_ = AppController.shared
		XCTAssertEqual(TouchBarHelper.currentPresentationMode, before)
		XCTAssertEqual(AppController.shared.screenLockObserverCount, 0)
		XCTAssertEqual(presenter.totalCalls, 0)
	}

	/// No screen or system sleep/wake observers under XCTest.
	func testNoSleepObserversUnderTests() {
		_ = AppController.shared
		XCTAssertEqual(AppController.shared.sleepObserverCount, 0)
		XCTAssertFalse(AppController.shared.isScreenAsleep)
	}

	/// Creating every registered widget and starting the shared sources installs no
	/// CoreAudio listener and polls nothing.
	func testBuddySourcesAreInertUnderTests() throws {
		installRecordingPresenter()
		let widgets = BuiltInWidgets.all.compactMap { ($0.principalClass as? PKWidget.Type)?.init() }
		XCTAssertTrue(widgets.contains { $0 is BuddyWidget })
		let token = OutputVolumeSource.default.observe { _ in }
		XCTAssertFalse(OutputVolumeSource.default.isRunning)
		XCTAssertEqual(CoreAudioOutputBackend.liveListenerCount, 0)
		token.cancel()
		let away = BuddyAwaySource.makeDefault(scheduler: FakeBuddyScheduler())
		XCTAssertTrue(away.isInert)
	}

	/// Creating every registered widget, observing the shared output source's volume and
	/// asking it to change the volume and mute installs no CoreAudio listener and writes
	/// nothing to the audio system.
	func testVolumeIsInertUnderTests() {
		installRecordingPresenter()
		_ = BuiltInWidgets.all.compactMap { ($0.principalClass as? PKWidget.Type)?.init() }
		let shared = OutputVolumeSource.default
		let token = shared.observeVolume { _ in }
		shared.setVolume(0.3)
		shared.setMuted(true)
		XCTAssertFalse(shared.isRunning)
		XCTAssertEqual(CoreAudioOutputBackend.liveListenerCount, 0)
		XCTAssertEqual(CoreAudioOutputBackend.writeCount, 0)
		token.cancel()
	}

	/// Creating the Discord widget under tests reads no Accessibility, installs no AX
	/// observer and starts no timer, even with the row active.
	func testDiscordIsInertUnderTests() throws {
		installRecordingPresenter()
		let widgets = BuiltInWidgets.all.compactMap { ($0.principalClass as? PKWidget.Type)?.init() }
		let widget = try XCTUnwrap(widgets.compactMap { $0 as? DiscordWidget }.first)
		XCTAssertTrue(widget.reader is InertAXReader)
		XCTAssertEqual(widget.row.observerCount, 0)
		XCTAssertFalse(widget.row.isPolling)
		XCTAssertFalse(widget.badge.isOnRow)
		XCTAssertEqual(widget.width, 0, "no Discord under tests")
		let direct = DiscordWidget()
		XCTAssertEqual(direct.row.observerCount, 0)
		XCTAssertFalse(direct.row.isPolling)
	}

	/// Creating every registered widget, and even starting the shared Now Playing source,
	/// sends no Apple event to Spotify (so no Automation prompt) and registers no
	/// distributed-notification observer.
	func testNowPlayingIsInertUnderTests() {
		installRecordingPresenter()
		let widgets = BuiltInWidgets.all.compactMap { ($0.principalClass as? PKWidget.Type)?.init() }
		XCTAssertTrue(widgets.contains { $0 is NowPlayingWidget })
		let shared = SpotifyNowPlayingSource.shared
		XCTAssertTrue(shared.scripting is InertSpotifyScripting)
		XCTAssertFalse(shared.scripting.isRunning())
		let token = shared.observe { _ in }
		shared.waitForQueue()
		token.cancel()
		XCTAssertEqual(LiveAppleEventSender.sentEventCount, 0)
		XCTAssertEqual(LiveAppleEventSender.permissionRequestCount, 0)
		XCTAssertEqual(SpotifyNowPlayingSource.liveDistributedObserverCount, 0)
	}

	/// Under XCTest the app's cover fetcher never fetches, even with the switch on and a
	/// track change posted where every widget listens: no session, no request.
	func testCoverFetcherIsInertUnderTests() {
		installRecordingPresenter()
		_ = makeIsolatedDefaults(for: self)
		Preferences[.spotifyCoversEnabled] = true
		let widgets = BuiltInWidgets.all.compactMap { ($0.principalClass as? PKWidget.Type)?.init() }
		XCTAssertTrue(widgets.contains { $0 is NowPlayingWidget })
		let shared = SpotifyArtworkFetcher.shared
		XCTAssertTrue(shared.isInert)
		let track = NowPlayingTrack(id: "spotify:track:x", title: "T", artist: "A", album: "B",
									artworkURL: "https://i.scdn.co/image/x", duration: 100, position: 0)
		NotificationCenter.default.post(name: .nowPlayingTrackDidChange, object: track)
		var answered = false
		shared.artwork(for: track) { image in
			XCTAssertNil(image)
			answered = true
		}
		XCTAssertTrue(answered)
		XCTAssertEqual(shared.requestCount, 0)
		XCTAssertFalse(shared.hasSession)
	}

}
