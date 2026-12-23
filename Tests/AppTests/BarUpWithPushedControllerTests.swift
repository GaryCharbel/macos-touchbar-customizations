//
//  BarUpWithPushedControllerTests.swift
//  AppTests
//
//  The lyrics view is pushed over the row, which marks the row itself not visible. The bar
//  is still up: the row's activity, double-Control, unlock and the availability retries
//  must treat it so. The presenter, the Touch Bar view lookup and the retries are stubs;
//  nothing reaches the real bar.
//

import XCTest
@testable import TouchbarCustomizations

final class BarUpWithPushedControllerTests: XCTestCase {

	private var presenter: RecordingSystemModalPresenter!
	private var scheduled: [() -> Void] = []
	private var touchBarView: NSView?
	private var source: LyricsFakeSource!

	// Made-up lines only.
	private let lyrics = Lyrics(lines: [LyricLine(time: 1, text: "the kettle sings at dawn")])
	private let track = NowPlayingTrack(id: "spotify:track:a", title: "Song", artist: "Nobody", album: "Nowhere",
										artworkURL: nil, duration: 180, position: 12)

	override func setUp() {
		super.setUp()
		// The layout tests change preferences: keep them off the real ones (the test host has the app's bundle id).
		_ = makeIsolatedDefaults(for: self)
		presenter = installRecordingPresenter()
		scheduled = []
		touchBarView = NSView()
		source = LyricsFakeSource()
		source.state = .playing(track)
		source.readAt = Date()
		let controller = AppController.shared
		let schedule = controller.scheduleAfter
		let lookup = controller.topLevelTouchBarView
		let previousDim = controller.markTouchBarDimmed
		let previousStatus = controller.dfrStatus
		controller.scheduleAfter = { [unowned self] _, block in self.scheduled.append(block) }
		controller.topLevelTouchBarView = { [unowned self] in self.touchBarView }
		controller.markTouchBarDimmed = { _ in }
		controller.dfrStatus = { 0x1 }
		addTeardownBlock {
			LyricsTouchBarController.current?.dismiss()
			controller.scheduleAfter = schedule
			controller.topLevelTouchBarView = lookup
			controller.markTouchBarDimmed = previousDim
			controller.dfrStatus = previousStatus
			if controller.isLocked {
				controller.screenDidUnlock()
			}
		}
	}

	/// The row, then the lyrics pushed over it.
	private func showLyrics() throws {
		AppController.shared.prepareTouchBar()
		LyricsTouchBarController.present(lyrics: lyrics, track: track, source: source)
		XCTAssertNotNil(LyricsTouchBarController.current)
		XCTAssertEqual(AppController.shared.rowController?.isVisible, false, "the push hides the row itself")
		XCTAssertEqual(presenter.presented, 2)
	}

	func testActivityStaysActiveWithLyricsUp() throws {
		try showLyrics()
		AppController.shared.refreshRowActivity()
		XCTAssertTrue(RowActivity.shared.isActive, "the lyrics view and its re-sync must not freeze")
		XCTAssertTrue(AppController.shared.isBarUp)
	}

	func testToggleWithLyricsUpHidesTheBar() throws {
		try showLyrics()
		AppController.shared.toggleVisibility()
		XCTAssertTrue(AppController.shared.isHiddenByUser)
		XCTAssertNil(AppController.shared.rowController)
		XCTAssertNil(LyricsTouchBarController.current)
		XCTAssertEqual(presenter.presented, 2, "the row is not rebuilt")
		XCTAssertFalse(AppController.shared.isBarUp)
	}

	func testUnlockWithLyricsStillUpKeepsThem() throws {
		try showLyrics()
		AppController.shared.screenDidLock()
		AppController.shared.screenDidUnlock()
		XCTAssertNotNil(LyricsTouchBarController.current)
		XCTAssertEqual(presenter.presented, 2, "the row is not rebuilt under the lyrics")
	}

	func testAvailabilityRetryCountsTheLyricsAsUp() throws {
		touchBarView = nil
		try showLyrics()
		XCTAssertFalse(RowActivity.shared.isActive, "no Touch Bar view yet")
		XCTAssertEqual(scheduled.count, 3)
		scheduled.forEach { $0() }
		XCTAssertTrue(RowActivity.shared.isActive)
	}

	/// A wake or undim with the lyrics up and the same layout keeps them: no rebuild.
	func testPrepareWithLyricsUpAndSameLayoutKeepsThem() throws {
		try showLyrics()
		AppController.shared.touchBarDidWake()
		XCTAssertNotNil(LyricsTouchBarController.current)
		XCTAssertEqual(presenter.presented, 2, "the row is not rebuilt under the lyrics")
		XCTAssertEqual(presenter.dismissed, 0)
	}

	/// A layout change still rebuilds the row (and the lyrics go with the old one).
	func testPrepareWithLyricsUpAndNewLayoutRebuilds() throws {
		Preferences[.layoutStyle] = LayoutStyle.fullWidth.rawValue
		try showLyrics()
		Preferences[.layoutStyle] = LayoutStyle.withControlStrip.rawValue
		AppController.shared.prepareTouchBar()
		XCTAssertNil(LyricsTouchBarController.current)
		XCTAssertEqual(presenter.presented, 3)
		XCTAssertEqual(AppController.shared.rowController?.isVisible, true)
	}

	func testBarIsNotUpWithoutARow() {
		XCTAssertFalse(AppController.shared.isBarUp)
		AppController.shared.prepareTouchBar()
		XCTAssertTrue(AppController.shared.isBarUp)
	}

}
