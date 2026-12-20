//
//  NowPlayingPreferencesTests.swift
//  AppTests
//
//  The Now Playing pane: one switch for Spotify covers, off by default. Preferences
//  live in memory; the fetcher and the widget get fakes and a private centre.
//

import XCTest
import PockKit
@testable import TouchbarCustomizations

final class NowPlayingPreferencesTests: XCTestCase {

	private var fetcher: FakeCoverFetcher!
	private var center: NotificationCenter!
	private var windows: [NSWindow] = []

	override func setUp() {
		super.setUp()
		_ = makeIsolatedDefaults(for: self)
		fetcher = FakeCoverFetcher()
		center = NotificationCenter()
	}

	override func tearDown() {
		windows.forEach { $0.contentView?.subviews.forEach { $0.removeFromSuperview() } }
		windows = []
		super.tearDown()
	}

	private func makePane() -> NowPlayingPreferencesViewController {
		let pane = NowPlayingPreferencesViewController(nibName: nil, bundle: nil)
		pane.fetcher = fetcher
		pane.notificationCenter = center
		_ = pane.view
		return pane
	}

	func testDefaultIsOff() {
		XCTAssertFalse(Preferences[.spotifyCoversEnabled] as Bool)
		let pane = makePane()
		XCTAssertFalse(pane.coversSwitch.isOn)
	}

	func testPaneTextAndLabels() {
		let pane = makePane()
		XCTAssertEqual(pane.titleLabel.stringValue, "SHOW SPOTIFY ALBUM COVERS")
		XCTAssertEqual(pane.noteLabel.stringValue, "Downloads the cover from Spotify (i.scdn.co) when the track changes.")
		XCTAssertEqual(pane.coversSwitch.accessibilityLabel(), "Show Spotify album covers")
		XCTAssertEqual(NowPlayingPreferencesViewController.nibName, "NowPlayingPreferences")
	}

	func testNowPlayingInfoHasPreferences() throws {
		let info = try XCTUnwrap(BuiltInWidgets.all.first { $0.bundleIdentifier == BuiltInWidgets.nowPlayingIdentifier })
		XCTAssertTrue(info.hasPreferences)
		XCTAssertTrue(info.preferencesClass == NowPlayingPreferencesViewController.self)
	}

	func testSwitchOnSavesAndTells() {
		let pane = makePane()
		var posts = 0
		let token = center.addObserver(forName: .spotifyCoversDidChange, object: nil, queue: nil) { _ in posts += 1 }
		defer { center.removeObserver(token) }
		pane.coversSwitch.toggle()
		XCTAssertTrue(Preferences[.spotifyCoversEnabled] as Bool)
		XCTAssertEqual(posts, 1)
		XCTAssertEqual(fetcher.clears, 0)
	}

	func testSwitchOffClearsCacheAndHidesCover() throws {
		Preferences[.spotifyCoversEnabled] = true
		let source = FakeNowPlayingSource()
		let activity = RowActivity(notificationCenter: NotificationCenter())
		let widget = NowPlayingWidget(source: source, muteSource: FakeMute(), activity: activity,
									  scheduler: FakeBuddyScheduler(), reduceMotion: { false },
									  openURL: { _ in }, workspaceCenter: NotificationCenter(),
									  notificationCenter: center, coverFetcher: fetcher,
									  coversEnabled: { Preferences[.spotifyCoversEnabled] },
									  launcherAppCount: { 0 }, layoutStyle: { .withControlStrip })
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 30), styleMask: [.borderless],
							  backing: .buffered, defer: true)
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(widget.view)
		windows.append(window)
		activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: true)
		let track = NowPlayingTrack(id: "spotify:track:a", title: "T", artist: "A", album: "B",
									artworkURL: "https://i.scdn.co/image/a", duration: 100, position: 1)
		fetcher.cache[track.id] = try XCTUnwrap(CoverPixelator.placeholder)
		source.set(.playing(track))
		XCTAssertFalse(widget.coverView.isHidden)

		let pane = makePane()
		XCTAssertTrue(pane.coversSwitch.isOn)
		pane.coversSwitch.toggle()
		XCTAssertFalse(Preferences[.spotifyCoversEnabled] as Bool)
		XCTAssertEqual(fetcher.clears, 1)
		XCTAssertTrue(fetcher.cache.isEmpty)
		XCTAssertTrue(widget.coverView.isHidden)
		XCTAssertNil(widget.coverView.image)
		XCTAssertEqual(widget.view.fittingSize.width, 186)
	}

	func testResetRestoresDefault() {
		Preferences[.spotifyCoversEnabled] = true
		let pane = makePane()
		pane.reset()
		XCTAssertFalse(Preferences[.spotifyCoversEnabled] as Bool)
		XCTAssertFalse(pane.coversSwitch.isOn)
		XCTAssertEqual(fetcher.clears, 1)
	}

}
