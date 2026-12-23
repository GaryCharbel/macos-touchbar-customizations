//
//  NowPlayingLyricsTests.swift
//  AppTests
//
//  The ♪ button in Now Playing and the lyrics switch. The fetcher is a fake that answers
//  when told to (nothing reaches the network), preferences live in memory, and the lyrics
//  controller is presented through an injected hook (nothing reaches the real bar).
//  Every line here is made up.
//

import Combine
import XCTest
import PockKit
@testable import TouchbarCustomizations

/// Stands in for the lyrics fetcher: records asks and answers when told to.
final class FakeLyricsFetcher: LyricsFetching {
	var cache: [String: Lyrics?] = [:]
	private(set) var requests: [NowPlayingTrack] = []
	private(set) var clears = 0
	private var pending: [(NowPlayingTrack, (Lyrics?) -> Void)] = []

	func lyrics(for track: NowPlayingTrack, completion: @escaping (Lyrics?) -> Void) {
		if let known = cache[TrackChangeDetector.identity(of: track)] {
			completion(known)
			return
		}
		requests.append(track)
		pending.append((track, completion))
	}

	func cachedLyrics(for track: NowPlayingTrack) -> Lyrics?? {
		return cache[TrackChangeDetector.identity(of: track)]
	}

	func clearCache() {
		clears += 1
		cache = [:]
		let waiting = pending
		pending = []
		waiting.forEach { $0.1(nil) }
	}

	/// Answers the waiting asks (only track `id`'s, when given) with `lyrics`. `remember: false`
	/// acts like a timeout (not cached).
	func answer(_ lyrics: Lyrics?, for id: String? = nil, remember: Bool = true) {
		let waiting = pending.filter { id == nil || $0.0.id == id }
		pending.removeAll { id == nil || $0.0.id == id }
		for (track, completion) in waiting {
			if remember {
				cache[TrackChangeDetector.identity(of: track)] = .some(lyrics)
			}
			completion(lyrics)
		}
	}
}

final class NowPlayingLyricsTests: XCTestCase {

	private var source: FakeNowPlayingSource!
	private var mute: FakeMute!
	private var activity: RowActivity!
	private var scheduler: FakeBuddyScheduler!
	private var center: NotificationCenter!
	private var fetcher: FakeLyricsFetcher!
	private var lyricsOn = true
	private var presented: [(Lyrics, NowPlayingTrack)] = []
	private var dismissals = 0
	/// Kept alive while it is `LyricsTouchBarController.current` (a weak reference).
	private var controller: LyricsTouchBarController?
	private var windows: [NSWindow] = []
	private var layout = LayoutStyle.withControlStrip

	private let lyricsA = Lyrics(lines: [LyricLine(time: 1, text: "a teapot hums in the attic"),
										 LyricLine(time: 4, text: "the stairs count to nine")])
	private let lyricsB = Lyrics(lines: [LyricLine(time: 2, text: "seven socks went sailing")])

	override func setUp() {
		super.setUp()
		_ = makeIsolatedDefaults(for: self)
		source = FakeNowPlayingSource()
		mute = FakeMute()
		activity = RowActivity(notificationCenter: NotificationCenter())
		scheduler = FakeBuddyScheduler()
		center = NotificationCenter()
		fetcher = FakeLyricsFetcher()
		lyricsOn = true
		presented = []
		dismissals = 0
		controller = nil
		layout = .withControlStrip
	}

	override func tearDown() {
		LyricsTouchBarController.current?.dismiss()
		LyricsTouchBarController.current = nil
		controller = nil
		windows.forEach { $0.contentView?.subviews.forEach { $0.removeFromSuperview() } }
		windows = []
		super.tearDown()
	}

	private func track(_ id: String = "spotify:track:a") -> NowPlayingTrack {
		return NowPlayingTrack(id: id, title: "Paper Kettle", artist: "Nobody Band", album: "Somewhere",
							   artworkURL: nil, duration: 200, position: 10)
	}

	private func makeWidget(present: ((Lyrics, NowPlayingTrack) -> Void)? = nil) -> NowPlayingWidget {
		return NowPlayingWidget(source: source,
								muteSource: mute,
								activity: activity,
								scheduler: scheduler,
								reduceMotion: { true },
								openURL: { _ in },
								workspaceCenter: NotificationCenter(),
								notificationCenter: center,
								coverFetcher: FakeCoverFetcher(),
								coversEnabled: { false },
								launcherAppCount: { 0 },
								layoutStyle: { [unowned self] in self.layout },
								lyrics: fetcher,
								lyricsEnabled: { [unowned self] in self.lyricsOn },
								presentLyrics: present ?? { [unowned self] lyrics, track in self.presented.append((lyrics, track)) },
								dismissLyrics: { [unowned self] in self.dismissals += 1 })
	}

	/// On an active row, in an off-screen window, showing `state`.
	private func activeWidget(_ state: NowPlayingState,
							  present: ((Lyrics, NowPlayingTrack) -> Void)? = nil) -> NowPlayingWidget {
		let widget = makeWidget(present: present)
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 30), styleMask: [.borderless],
							  backing: .buffered, defer: true)
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(widget.view)
		windows.append(window)
		activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: true)
		source.set(state)
		return widget
	}

	private func trackChanged(_ track: NowPlayingTrack) {
		center.post(name: .nowPlayingTrackDidChange, object: track)
	}

	/// A widget showing track A with its lyrics found, so the button shows.
	private func widgetWithLyrics(present: ((Lyrics, NowPlayingTrack) -> Void)? = nil) -> NowPlayingWidget {
		let widget = activeWidget(.playing(track()), present: present)
		trackChanged(track())
		fetcher.answer(lyricsA)
		XCTAssertFalse(widget.lyricsButton.isHidden)
		return widget
	}

	private func tint(_ widget: NowPlayingWidget) -> PixelColor? {
		return (widget.lyricsButton as? NowPlayingGlyphButton)?.color
	}

	// MARK: Visibility

	func testButtonHiddenUntilLyricsFound() {
		let widget = activeWidget(.playing(track()))
		XCTAssertTrue(widget.lyricsButton.isHidden, "nothing looked up yet")
		trackChanged(track())
		XCTAssertEqual(fetcher.requests.count, 1)
		XCTAssertTrue(widget.lyricsButton.isHidden, "still looking")
		fetcher.answer(nil)
		XCTAssertTrue(widget.lyricsButton.isHidden, "no lyrics for this track")

		trackChanged(track("spotify:track:b"))
		source.set(.playing(track("spotify:track:b")))
		XCTAssertTrue(widget.lyricsButton.isHidden)
		fetcher.answer(lyricsB)
		XCTAssertFalse(widget.lyricsButton.isHidden)
		XCTAssertEqual(widget.lyricsButton.accessibilityLabel(), "Lyrics")
		XCTAssertTrue(widget.contentViews.contains(widget.lyricsButton))

		// Paused keeps it; stopped hides it with everything else.
		source.set(.paused(track("spotify:track:b")))
		XCTAssertFalse(widget.lyricsButton.isHidden)
		source.set(.stopped)
		XCTAssertTrue(widget.lyricsButton.isHidden)
	}

	func testButtonHiddenWhenSwitchOff() {
		lyricsOn = false
		fetcher.cache[TrackChangeDetector.identity(of: track())] = .some(lyricsA)
		let widget = activeWidget(.playing(track()))
		trackChanged(track())
		trackChanged(track("spotify:track:b"))
		XCTAssertTrue(fetcher.requests.isEmpty, "never asked while the switch is off")
		XCTAssertTrue(widget.lyricsButton.isHidden)
	}

	/// A track whose lyrics are already in memory shows the button without a request
	/// (a widget rebuilt mid-song, or a track played again).
	func testCachedLyricsShownWithoutRequest() {
		fetcher.cache[TrackChangeDetector.identity(of: track())] = .some(lyricsA)
		let widget = activeWidget(.playing(track()))
		XCTAssertFalse(widget.lyricsButton.isHidden)
		XCTAssertTrue(fetcher.requests.isEmpty)
	}

	func testNoLookupWhileOffTheRowOrInactive() {
		let widget = makeWidget()
		activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: true)
		trackChanged(track())
		XCTAssertTrue(fetcher.requests.isEmpty, "not in a window")
		_ = widget
	}

	/// Gary: the ♪ goes after ⏭, in a hit area as big as the others. It is at the widget's right
	/// end and always reserved, so neither the width, the text window nor the transport
	/// buttons move when it shows or hides.
	func testWidthUnchangedWhenButtonToggles() {
		let widget = activeWidget(.playing(track()))
		widget.view.layoutSubtreeIfNeeded()
		let hiddenWidth = widget.view.fittingSize.width
		let transport = [widget.previousButton, widget.playPauseButton, widget.nextButton]
		func frames() -> [NSRect] {
			return transport.map(\.frame) + transport.map(\.glyphView.frame) + [widget.lyricsButton.frame]
		}
		let hiddenFrames = frames()
		XCTAssertEqual(hiddenWidth, 186)
		XCTAssertEqual(widget.progressView.frame.width, 66)
		XCTAssertTrue(widget.lyricsButton.isHidden)
		XCTAssertEqual(widget.lyricsButton.frame, NSRect(x: 158, y: 0, width: 28, height: 30), "reserved while hidden")
		trackChanged(track())
		fetcher.answer(lyricsA)
		XCTAssertFalse(widget.lyricsButton.isHidden)
		widget.view.layoutSubtreeIfNeeded()
		XCTAssertEqual(widget.view.fittingSize.width, hiddenWidth)
		XCTAssertEqual(widget.progressView.frame.width, 66, "the text window keeps its width")
		XCTAssertEqual(frames(), hiddenFrames, "nothing moves")
		// After ⏭, as wide as it, the glyph centred.
		let glyph = widget.lyricsButton.convert((widget.lyricsButton as? NowPlayingGlyphButton)?.glyphView.frame ?? .zero,
												to: widget.view)
		XCTAssertEqual(glyph, NSRect(x: 165, y: 8, width: 14, height: 14))
		XCTAssertEqual(widget.nextButton.frame.maxX, widget.lyricsButton.frame.minX)
		XCTAssertEqual(widget.nextButton.frame.width, widget.lyricsButton.frame.width)
		// Its edges belong to it alone; the next button's last point is still the next button.
		for (x, expected) in [(158.0, widget.lyricsButton), (185.5, widget.lyricsButton), (157.5, widget.nextButton)] {
			let point = widget.view.convert(NSPoint(x: x, y: 15), to: widget.view.superview)
			XCTAssertTrue(widget.view.hitTest(point) === expected, "x \(x)")
		}
		// The muted glyph still comes out of the end of the text window.
		mute.set(true)
		XCTAssertEqual(widget.progressView.frame.width, 66 - 24)
		XCTAssertEqual(widget.muteView.frame.maxX, 66 - 2)
		XCTAssertEqual(widget.view.fittingSize.width, hiddenWidth)
		XCTAssertEqual(frames(), hiddenFrames)
		mute.set(false)
		source.set(.playing(track("spotify:track:b")))
		XCTAssertTrue(widget.lyricsButton.isHidden, "a new track hides it until its lookup succeeds")
		XCTAssertEqual(widget.progressView.frame.width, 66)
		XCTAssertEqual(widget.view.fittingSize.width, hiddenWidth)
		XCTAssertEqual(frames(), hiddenFrames)
	}

	/// Opt-in previews of the widget with the ♪ showing, at 2x, in Gary's full-width layout.
	/// Made-up titles only.
	func testWritesPolishPreviewsWhenAsked() throws {
		guard let dir = ProcessInfo.processInfo.environment["LYRICS_PREVIEW_DIR"] else {
			throw XCTSkip("Set TEST_RUNNER_LYRICS_PREVIEW_DIR to write previews")
		}
		try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		layout = .fullWidth
		for (name, title, artist) in [("polish-nowplaying-ar", "أغنية تجريبية", "فنان"),
									  ("polish-nowplaying-en", "Paper Kettle", "Nobody Band")] {
			let song = NowPlayingTrack(id: "spotify:track:\(name)", title: title, artist: artist, album: "Somewhere",
									   artworkURL: nil, duration: 200, position: 80)
			let widget = activeWidget(.playing(song))
			trackChanged(song)
			fetcher.answer(lyricsA)
			XCTAssertFalse(widget.lyricsButton.isHidden)
			let view = try XCTUnwrap(widget.view)
			view.frame = NSRect(x: 0, y: 0, width: view.fittingSize.width, height: 30)
			view.layoutSubtreeIfNeeded()
			let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 2,
				pixelsHigh: 60, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
				colorSpaceName: .calibratedRGB, bitmapFormat: [], bytesPerRow: 0, bitsPerPixel: 0))
			rep.size = view.bounds.size
			let ctx = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
			ctx.cgContext.setFillColor(NSColor.black.cgColor)
			ctx.cgContext.fill(CGRect(origin: .zero, size: view.bounds.size))
			view.cacheDisplay(in: view.bounds, to: rep)
			let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
			try png.write(to: URL(fileURLWithPath: dir + "/\(name).png"))
		}
	}

	func testLateResultForOldTrackIgnored() {
		let widget = activeWidget(.playing(track()))
		trackChanged(track())
		trackChanged(track("spotify:track:b"))
		source.set(.playing(track("spotify:track:b")))
		// A's answer arrives after the change to B; B's lookup is still out.
		fetcher.answer(lyricsA, for: "spotify:track:a")
		XCTAssertTrue(widget.lyricsButton.isHidden)
		fetcher.answer(nil, for: "spotify:track:b")
		XCTAssertTrue(widget.lyricsButton.isHidden)
	}

	// MARK: Tap

	func testTapPresentsLyrics() {
		let widget = widgetWithLyrics()
		widget.lyricsButton.performClick(nil)
		XCTAssertEqual(presented.count, 1)
		XCTAssertEqual(presented.first?.0, lyricsA)
		XCTAssertEqual(presented.first?.1.id, "spotify:track:a")
	}

	func testButtonRedWhileOpen() {
		let widget = widgetWithLyrics(present: { [unowned self] lyrics, track in
			self.controller = LyricsTouchBarController.make(lyrics: lyrics, track: track, source: self.source,
															 scheduler: self.scheduler, activity: self.activity,
															 reduceMotion: { true }, width: 1085)
			LyricsTouchBarController.current = self.controller
		})
		XCTAssertEqual(tint(widget), Palette.lavender)
		widget.lyricsButton.performClick(nil)
		XCTAssertNotNil(LyricsTouchBarController.current)
		XCTAssertEqual(tint(widget), Palette.red)
		LyricsTouchBarController.current = nil
		center.post(name: .lyricsViewDidChange, object: nil)
		XCTAssertEqual(tint(widget), Palette.lavender)
	}

	/// While the lyrics are open, the controller asks about each new track on every source
	/// update. One request per track, and every lookup ends in `lyricsDidResolve`.
	func testNewTrackLookupWhileOpenAsksOnceAndResolves() throws {
		let widget = widgetWithLyrics(present: { [unowned self] lyrics, track in
			let controller = LyricsTouchBarController.make(lyrics: lyrics, track: track, source: self.source,
														   scheduler: self.scheduler, activity: self.activity,
														   reduceMotion: { true }, width: 1085)
			controller.start()
			self.controller = controller
			LyricsTouchBarController.current = controller
		})
		widget.lyricsButton.performClick(nil)
		let open = try XCTUnwrap(controller)
		XCTAssertTrue(open.isRunning)
		XCTAssertEqual(fetcher.requests.map(\.id), ["spotify:track:a"])

		source.set(.playing(track("spotify:track:b")))
		var moved = track("spotify:track:b")
		moved = NowPlayingTrack(id: moved.id, title: moved.title, artist: moved.artist, album: moved.album,
								artworkURL: nil, duration: moved.duration, position: 12)
		source.set(.playing(moved))
		source.set(.paused(moved))
		XCTAssertEqual(fetcher.requests.map(\.id), ["spotify:track:a", "spotify:track:b"], "one request for B, however often it is asked")
		XCTAssertTrue(open.isRunning, "blank while B is looked up")
		fetcher.answer(lyricsB)
		XCTAssertTrue(open.isRunning)
		XCTAssertEqual(open.lyricsView?.lyrics, lyricsB)

		// A failed lookup (not cached) ends too: the view pops, and nothing is asked again.
		source.set(.playing(track("spotify:track:c")))
		fetcher.answer(nil, remember: false)
		XCTAssertFalse(open.isRunning)
		source.set(.playing(track("spotify:track:c")))
		XCTAssertEqual(fetcher.requests.map(\.id), ["spotify:track:a", "spotify:track:b", "spotify:track:c"])
	}

	// MARK: Switch

	func testSwitchOffPopsAndClears() {
		let widget = widgetWithLyrics()
		lyricsOn = false
		center.post(name: .nowPlayingLyricsDidChange, object: nil)
		XCTAssertEqual(fetcher.clears, 1)
		XCTAssertEqual(dismissals, 1)
		XCTAssertTrue(widget.lyricsButton.isHidden)
		XCTAssertEqual(widget.progressView.frame.width, 66)
		trackChanged(track("spotify:track:b"))
		XCTAssertEqual(fetcher.requests.count, 1, "no request after the switch went off")
	}

	func testSwitchOnDoesNotClear() {
		let widget = widgetWithLyrics()
		center.post(name: .nowPlayingLyricsDidChange, object: nil)
		XCTAssertEqual(fetcher.clears, 0)
		XCTAssertEqual(dismissals, 0)
		XCTAssertFalse(widget.lyricsButton.isHidden)
	}

	/// Turning the switch on is consent: the track already playing is looked up once.
	func testSwitchOnLooksUpPlayingTrackOnce() {
		lyricsOn = false
		let widget = activeWidget(.playing(track()))
		XCTAssertTrue(fetcher.requests.isEmpty)
		lyricsOn = true
		center.post(name: .nowPlayingLyricsDidChange, object: nil)
		XCTAssertEqual(fetcher.requests.map(\.id), ["spotify:track:a"])
		center.post(name: .nowPlayingLyricsDidChange, object: nil)
		XCTAssertEqual(fetcher.requests.count, 1, "on again while the request is out: no second request")
		fetcher.answer(lyricsA)
		XCTAssertFalse(widget.lyricsButton.isHidden)
		center.post(name: .nowPlayingLyricsDidChange, object: nil)
		center.post(name: .nowPlayingLyricsDidChange, object: nil)
		XCTAssertEqual(fetcher.requests.count, 1, "already known: no second request")
	}

	func testSwitchOnWhilePausedLooksUp() {
		lyricsOn = false
		let widget = activeWidget(.paused(track()))
		lyricsOn = true
		center.post(name: .nowPlayingLyricsDidChange, object: nil)
		XCTAssertEqual(fetcher.requests.count, 1)
		_ = widget
	}

	func testSwitchOnWithNothingPlayingOrInactiveAsksNothing() {
		lyricsOn = false
		let widget = activeWidget(.stopped)
		lyricsOn = true
		center.post(name: .nowPlayingLyricsDidChange, object: nil)
		XCTAssertTrue(fetcher.requests.isEmpty, "nothing playing")
		lyricsOn = false
		source.set(.playing(track()))
		activity.update(rowVisible: false, locked: false, screensAsleep: false, touchBarAvailable: true)
		lyricsOn = true
		center.post(name: .nowPlayingLyricsDidChange, object: nil)
		XCTAssertTrue(fetcher.requests.isEmpty, "row inactive")
		_ = widget
	}

	// MARK: Preferences

	func testPaneLyricsSwitchTextAndDefault() {
		XCTAssertFalse(Preferences[.nowPlayingLyricsEnabled] as Bool)
		let pane = makePane()
		XCTAssertFalse(pane.lyricsSwitch.isOn)
		XCTAssertEqual(pane.lyricsTitleLabel.stringValue, "SHOW LYRICS (LOOKS THEM UP ONLINE)")
		XCTAssertEqual(pane.lyricsNoteLabel.stringValue, "Sends the song title, artist, album and length to lrclib.net.")
		XCTAssertEqual(pane.lyricsSwitch.accessibilityLabel(), "Show lyrics (looks them up online)")
	}

	func testPaneLyricsSwitchSavesAndTells() {
		let pane = makePane()
		var posts = 0
		let token = center.addObserver(forName: .nowPlayingLyricsDidChange, object: nil, queue: nil) { _ in posts += 1 }
		defer { center.removeObserver(token) }
		pane.lyricsSwitch.toggle()
		XCTAssertTrue(Preferences[.nowPlayingLyricsEnabled] as Bool)
		XCTAssertEqual(posts, 1)
		XCTAssertEqual(fetcher.clears, 0)
		pane.lyricsSwitch.toggle()
		XCTAssertFalse(Preferences[.nowPlayingLyricsEnabled] as Bool)
		XCTAssertEqual(posts, 2)
		XCTAssertEqual(fetcher.clears, 1)
	}

	func testPaneResetTurnsLyricsOff() {
		Preferences[.nowPlayingLyricsEnabled] = true
		let pane = makePane()
		XCTAssertTrue(pane.lyricsSwitch.isOn)
		pane.reset()
		XCTAssertFalse(Preferences[.nowPlayingLyricsEnabled] as Bool)
		XCTAssertFalse(pane.lyricsSwitch.isOn)
	}

	private func makePane() -> NowPlayingPreferencesViewController {
		let pane = NowPlayingPreferencesViewController(nibName: nil, bundle: nil)
		pane.fetcher = FakeCoverFetcher()
		pane.lyricsFetcher = fetcher
		pane.notificationCenter = center
		_ = pane.view
		return pane
	}

}
