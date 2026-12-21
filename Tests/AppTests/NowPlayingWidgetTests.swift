//
//  NowPlayingWidgetTests.swift
//  AppTests
//
//  The widget gets a fake source, mute source, scheduler and opener, and its own
//  RowActivity: nothing reaches Spotify, the audio system or real time.
//

import Combine
import XCTest
import PockKit
@testable import TouchbarCustomizations

final class FakeNowPlayingSource: NowPlayingSourcing {
	var state: NowPlayingState = .unavailable
	var readAt = Date(timeIntervalSinceReferenceDate: 1000)
	private var handlers: [Int: (NowPlayingState) -> Void] = [:]
	private var nextID = 0
	private(set) var commands: [SpotifyCommand] = []
	var observerCount: Int { handlers.count }

	func position(at date: Date) -> TimeInterval {
		switch state {
		case .playing(let track):
			return min(max(0, track.position + date.timeIntervalSince(readAt)), max(0, track.duration))
		case .paused(let track):
			return min(max(0, track.position), max(0, track.duration))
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

	func send(_ command: SpotifyCommand) {
		commands.append(command)
	}

	func set(_ state: NowPlayingState) {
		self.state = state
		handlers.values.forEach { $0(state) }
	}
}

/// Counts what would reach Spotify; answers every read with "stopped".
private final class CountingAppleEventSender: AppleEventSending {
	private let lock = NSLock()
	private var _events = 0
	private var _requests = 0
	var events: Int { lock.lock(); defer { lock.unlock() }; return _events }
	var permissionRequests: Int { lock.lock(); defer { lock.unlock() }; return _requests }
	/// Fulfilled on every event, so a test can wait for the first one.
	let eventSent: XCTestExpectation = {
		let e = XCTestExpectation(description: "an Apple event was sent")
		e.assertForOverFulfill = false
		return e
	}()

	func send(_ event: NSAppleEventDescriptor, timeout: TimeInterval) throws -> NSAppleEventDescriptor {
		lock.lock(); _events += 1; lock.unlock()
		eventSent.fulfill()
		return NSAppleEventDescriptor(enumCode: SpotifyAppleEvents.Codes.stopped)
	}

	func requestPermission(_ target: NSAppleEventDescriptor) -> OSStatus {
		lock.lock(); _requests += 1; lock.unlock()
		return noErr
	}
}

final class FakeMute: OutputMuting {
	var isMuted = false
	private var handlers: [Int: (Bool) -> Void] = [:]
	private var nextID = 0
	var observerCount: Int { handlers.count }

	func observe(_ handler: @escaping (Bool) -> Void) -> AnyCancellable {
		let id = nextID
		nextID += 1
		handlers[id] = handler
		return AnyCancellable { [weak self] in
			self?.handlers[id] = nil
		}
	}

	func set(_ muted: Bool) {
		isMuted = muted
		handlers.values.forEach { $0(muted) }
	}
}

/// Stands in for the cover fetcher: records asks and answers when told to.
final class FakeCoverFetcher: CoverFetching {
	var cache: [String: CGImage] = [:]
	private(set) var requests: [NowPlayingTrack] = []
	private(set) var clears = 0
	private var pending: [(NowPlayingTrack, (CGImage?) -> Void)] = []

	func cachedCover(for track: NowPlayingTrack) -> CGImage? {
		return cache[track.id]
	}

	func artwork(for track: NowPlayingTrack, completion: @escaping (CGImage?) -> Void) {
		requests.append(track)
		pending.append((track, completion))
	}

	func clearCache() {
		clears += 1
		cache = [:]
	}

	/// Answers every waiting ask with `image` (and caches it, as the real fetcher does).
	func answer(_ image: CGImage?) {
		let waiting = pending
		pending = []
		for (track, completion) in waiting {
			if let image {
				cache[track.id] = image
			}
			completion(image)
		}
	}
}

final class NowPlayingWidgetTests: XCTestCase {

	private var source: FakeNowPlayingSource!
	private var mute: FakeMute!
	private var activity: RowActivity!
	private var scheduler: FakeBuddyScheduler!
	private var workspace: NotificationCenter!
	private var reduceMotion = false
	private var opened: [URL] = []
	private var now = Date(timeIntervalSinceReferenceDate: 1000)
	private var covers: FakeCoverFetcher!
	private var coversOn = false
	private var launcherApps = 0
	private var center: NotificationCenter!
	private var layout = LayoutStyle.withControlStrip

	override func setUp() {
		super.setUp()
		_ = makeIsolatedDefaults(for: self)
		source = FakeNowPlayingSource()
		mute = FakeMute()
		activity = RowActivity(notificationCenter: NotificationCenter())
		scheduler = FakeBuddyScheduler()
		workspace = NotificationCenter()
		reduceMotion = false
		opened = []
		now = Date(timeIntervalSinceReferenceDate: 1000)
		covers = FakeCoverFetcher()
		coversOn = false
		launcherApps = 0
		center = NotificationCenter()
		layout = .withControlStrip
	}

	private func makeWidget() -> NowPlayingWidget {
		return NowPlayingWidget(source: source,
								muteSource: mute,
								activity: activity,
								scheduler: scheduler,
								reduceMotion: { [unowned self] in self.reduceMotion },
								now: { [unowned self] in self.now },
								openURL: { [unowned self] in self.opened.append($0) },
								workspaceCenter: workspace,
								notificationCenter: center,
								coverFetcher: covers,
								coversEnabled: { [unowned self] in self.coversOn },
								launcherAppCount: { [unowned self] in self.launcherApps },
								layoutStyle: { [unowned self] in self.layout })
	}

	private func setActive(_ active: Bool) {
		activity.update(rowVisible: active, locked: false, screensAsleep: false, touchBarAvailable: true)
	}

	private func track(title: String = "Bohemian Rhapsody", position: TimeInterval = 259, duration: TimeInterval = 354) -> NowPlayingTrack {
		return NowPlayingTrack(id: "spotify:track:a", title: title, artist: "Queen", album: "A Night at the Opera",
							   artworkURL: nil, duration: duration, position: position)
	}

	/// Off-screen windows standing in for the Touch Bar's; never ordered front.
	private var windows: [NSWindow] = []

	/// Puts the widget's view in a window, as the row does when it shows the item.
	private func putOnScreen(_ widget: NowPlayingWidget) {
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 30), styleMask: [.borderless],
							  backing: .buffered, defer: true)
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(widget.view)
		windows.append(window)
	}

	override func tearDown() {
		windows.forEach { $0.contentView?.subviews.forEach { $0.removeFromSuperview() } }
		windows = []
		super.tearDown()
	}

	private func activeWidget(_ state: NowPlayingState) -> NowPlayingWidget {
		let widget = makeWidget()
		putOnScreen(widget)
		setActive(true)
		source.set(state)
		return widget
	}

	// MARK: Visibility

	func testCollapsedWhenUnavailable() {
		let widget = activeWidget(.unavailable)
		widget.view.layoutSubtreeIfNeeded()
		XCTAssertEqual(widget.view.fittingSize.width, 0)
		XCTAssertEqual(widget.view.fittingSize.height, 30)
		XCTAssertFalse(widget.view.isHidden, "collapsed by width, not hidden")
	}

	func testHiddenWhenNoTrack() {
		for state in [NowPlayingState.unavailable, .stopped] {
			let widget = activeWidget(state)
			XCTAssertEqual(widget.view.fittingSize.width, 0, "\(state)")
			XCTAssertTrue(widget.contentViews.allSatisfy(\.isHidden), "no idle text for \(state)")
		}
		let widget = activeWidget(.playing(track()))
		XCTAssertEqual(widget.view.fittingSize.width, 186)
		source.set(.stopped)
		XCTAssertEqual(widget.view.fittingSize.width, 0)
	}

	func testWidthsMatchTheBudget() {
		XCTAssertEqual(NowPlayingWidget.width(textWindow: 116), 186)
		XCTAssertEqual(NowPlayingWidget.width(textWindow: 100), 170)
		XCTAssertEqual(NowPlayingWidget.width(textWindow: 260), 330)
		XCTAssertEqual(NowPlayingWidget.width(textWindow: 260, coversOn: true), 366)
	}

	/// Every combination: full width is 260 pt; next to the Control Strip 116 pt, or 100 pt
	/// with 8 or more Launcher apps, covers on or off.
	func testTextWindowTable() {
		for covers in [false, true] {
			for apps in [0, 6, 7, 8, 9, 20] {
				XCTAssertEqual(NowPlayingWidget.textWindow(layout: .fullWidth, launcherApps: apps, coversOn: covers), 260,
							   "full width, \(apps) apps, covers \(covers)")
				XCTAssertEqual(NowPlayingWidget.textWindow(layout: .withControlStrip, launcherApps: apps, coversOn: covers),
							   apps >= 8 ? 100 : 116, "control strip, \(apps) apps, covers \(covers)")
			}
		}
	}

	/// While Discord's voice status is on, the full-width text window is 152 pt (spec A4);
	/// next to the Control Strip nothing changes. The widget follows the switch live.
	func testTextWindowShrinksWhileVoiceStatusOn() {
		XCTAssertEqual(NowPlayingWidget.voiceStatusTextWindow, 152)
		for covers in [false, true] {
			for apps in [0, 6, 8] {
				XCTAssertEqual(NowPlayingWidget.textWindow(layout: .fullWidth, launcherApps: apps, coversOn: covers,
														   voiceStatusOn: true), 152)
				XCTAssertEqual(NowPlayingWidget.textWindow(layout: .withControlStrip, launcherApps: apps,
														   coversOn: covers, voiceStatusOn: true), apps >= 8 ? 100 : 116)
			}
		}
		layout = .fullWidth
		let widget = activeWidget(.playing(coverTrack()))
		XCTAssertEqual(widget.progressView.frame.width, 260)
		Preferences[.discordVoiceStatusEnabled] = true
		center.post(name: .discordVoiceStatusDidChange, object: nil)
		XCTAssertEqual(widget.progressView.frame.width, 152)
		XCTAssertEqual(widget.view.fittingSize.width, 330 - 108)
		Preferences[.discordVoiceStatusEnabled] = false
		center.post(name: .discordVoiceStatusDidChange, object: nil)
		XCTAssertEqual(widget.progressView.frame.width, 260)
	}

	func testFullWidthWidths() {
		layout = .fullWidth
		launcherApps = 8
		let widget = activeWidget(.playing(coverTrack()))
		XCTAssertEqual(widget.view.fittingSize.width, 330)
		XCTAssertEqual(widget.progressView.frame.width, 260)
		XCTAssertEqual(widget.nextButton.frame.maxX, 330)
		coversOn = true
		let covered = activeWidget(.playing(coverTrack()))
		XCTAssertEqual(covered.view.fittingSize.width, 366)
		XCTAssertEqual(covered.progressView.frame.width, 260)
		mute.set(true)
		XCTAssertEqual(covered.progressView.frame.width, 236, "the mute glyph takes 24 pt from the window")
	}

	/// Changing the layout in Preferences re-lays the widget out without a new one.
	func testLayoutChangeReLaysOutLive() {
		let widget = activeWidget(.playing(coverTrack()))
		XCTAssertEqual(widget.view.fittingSize.width, 186)
		layout = .fullWidth
		center.post(name: .shouldReloadRow, object: nil)
		XCTAssertEqual(widget.view.fittingSize.width, 330)
		XCTAssertEqual(widget.progressView.frame.width, 260)
		XCTAssertEqual(widget.nextButton.frame.maxX, 330)
		layout = .withControlStrip
		center.post(name: .shouldReloadRow, object: nil)
		XCTAssertEqual(widget.view.fittingSize.width, 186)
		XCTAssertEqual(widget.nextButton.frame.maxX, 186)
	}

	// MARK: Controls

	func testTapPlayPauseSendsCommand() {
		let widget = activeWidget(.playing(track()))
		widget.playPauseButton.performClick(nil)
		widget.nextButton.performClick(nil)
		widget.previousButton.performClick(nil)
		XCTAssertEqual(source.commands, [.playPause, .next, .previous])
		XCTAssertEqual(widget.previousButton.accessibilityLabel(), "Previous")
		XCTAssertEqual(widget.playPauseButton.accessibilityLabel(), "Play or pause")
		XCTAssertEqual(widget.nextButton.accessibilityLabel(), "Next")
		XCTAssertEqual(widget.customizationLabel, "Now Playing")
	}

	/// Each button is a 24 x 30 pt hit area centred on its 14 pt glyph.
	func testButtonHitAreas() {
		let widget = activeWidget(.playing(track()))
		let buttons = [widget.previousButton, widget.playPauseButton, widget.nextButton]
		// The hit areas tile the controls: from the end of the text window to the edge.
		XCTAssertEqual(buttons.map(\.frame.minX), [116, 143, 167])
		XCTAssertEqual(buttons.map(\.frame.maxX), [143, 167, 186])
		XCTAssertTrue(buttons.allSatisfy { $0.frame.minY == 0 && $0.frame.height == 30 })
		XCTAssertEqual(widget.playPauseButton.frame.width, 24)
		// The glyphs stay where the mock puts them: x = 124, 148, 172 pt, y = 8 pt.
		let glyphs = buttons.map { $0.convert($0.glyphView.frame, to: widget.view) }
		XCTAssertEqual(glyphs.map(\.minX), [124, 148, 172])
		XCTAssertTrue(glyphs.allSatisfy { $0.minY == 8 && $0.width == 14 && $0.height == 14 })
		for (button, glyph) in zip(buttons, glyphs) {
			XCTAssertTrue(button.frame.contains(glyph))
		}
		XCTAssertTrue(buttons.allSatisfy { $0.frame.maxX <= widget.view.fittingSize.width })
	}

	func testPlayPauseGlyphShowsTheAction() {
		let widget = activeWidget(.playing(track()))
		XCTAssertEqual(widget.playPauseGlyph, NowPlayingGlyphs.pause)
		source.set(.paused(track()))
		XCTAssertEqual(widget.playPauseGlyph, NowPlayingGlyphs.play)
	}

	func testNotPermittedShowsAllow() {
		let widget = activeWidget(.notPermitted)
		XCTAssertEqual(widget.view.fittingSize.width, 58)
		XCTAssertFalse(widget.allowButton.isHidden)
		XCTAssertTrue(widget.previousButton.isHidden)
		XCTAssertTrue(widget.playPauseButton.isHidden)
		XCTAssertTrue(widget.nextButton.isHidden)
		XCTAssertTrue(widget.titleLabel.isHidden)
		widget.allowButton.performClick(nil)
		XCTAssertEqual(opened.map(\.absoluteString), ["x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"])
		XCTAssertTrue(source.commands.isEmpty)
		source.set(.playing(track()))
		XCTAssertTrue(widget.allowButton.isHidden)
	}

	// MARK: Progress

	func testProgressFractionIsClamped() {
		XCTAssertEqual(NowPlayingWidget.progressFraction(position: 100, duration: 200), 0.5)
		XCTAssertEqual(NowPlayingWidget.progressFraction(position: -5, duration: 200), 0)
		XCTAssertEqual(NowPlayingWidget.progressFraction(position: 500, duration: 200), 1)
		XCTAssertEqual(NowPlayingWidget.progressFraction(position: 10, duration: 0), 0)
		XCTAssertEqual(NowPlayingWidget.progressFraction(position: .nan, duration: 100), 0)
		XCTAssertEqual(NowPlayingWidget.progressFraction(position: 10, duration: -1), 0)
		// The fill snaps to whole font pixels (2 pt).
		XCTAssertEqual(NowPlayingWidget.fillWidth(fraction: 0.5, window: 116), 58)
		XCTAssertEqual(NowPlayingWidget.fillWidth(fraction: 259.0 / 354.0, window: 116), 84)
		XCTAssertEqual(NowPlayingWidget.fillWidth(fraction: 1, window: 116), 116)
		XCTAssertEqual(NowPlayingWidget.fillWidth(fraction: 0, window: 116), 0)
	}

	func testProgressRedrawsAtMostOncePerSecond() {
		let widget = activeWidget(.playing(track(position: 0, duration: 100)))
		let start = widget.progressUpdates
		XCTAssertEqual(scheduler.pendingDelays, [1000])
		for second in 1...5 {
			now = now.addingTimeInterval(1)
			scheduler.advance(by: 1000)
			XCTAssertEqual(widget.progressUpdates, start + second)
		}
		XCTAssertTrue(scheduler.requestedDelays.allSatisfy { $0 >= 1000 }, "\(scheduler.requestedDelays)")
		XCTAssertEqual(widget.progressView.fraction, 0.05, accuracy: 0.0001)
		XCTAssertEqual(widget.progressView.isLive, true)
		source.set(.paused(track(position: 5, duration: 100)))
		XCTAssertEqual(scheduler.pendingCount, 0, "no ticking while paused")
		XCTAssertFalse(widget.progressView.isLive)
	}

	func testProgressStaticWithReduceMotion() {
		reduceMotion = true
		let widget = activeWidget(.playing(track(position: 10, duration: 100)))
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertEqual(widget.progressView.fraction, 0.1, accuracy: 0.0001)
		now = now.addingTimeInterval(30)
		scheduler.advance(by: 30_000)
		XCTAssertEqual(widget.progressView.fraction, 0.1, accuracy: 0.0001)
		source.set(.playing(track(position: 50, duration: 100)))
		XCTAssertEqual(widget.progressView.fraction, 0.8, accuracy: 0.0001, "a state change updates it (extrapolated from readAt)")
		// Reduce Motion turned off: ticking starts.
		reduceMotion = false
		workspace.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
		XCTAssertEqual(scheduler.pendingDelays, [1000])
	}

	func testNoTickingWhileInactive() {
		let widget = activeWidget(.playing(track()))
		XCTAssertEqual(scheduler.pendingCount, 1)
		setActive(false)
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertEqual(source.observerCount, 0)
		XCTAssertEqual(mute.observerCount, 0)
		XCTAssertFalse(widget.titleLabel.isScrolling)
		setActive(true)
		XCTAssertEqual(scheduler.pendingCount, 1)
		XCTAssertEqual(source.observerCount, 1)
	}

	// MARK: Mute

	func testMuteGlyphFollowsInjectedSource() {
		let widget = activeWidget(.playing(track()))
		XCTAssertTrue(widget.muteView.isHidden)
		XCTAssertEqual(widget.visibleTextWindow, 116)
		mute.set(true)
		XCTAssertFalse(widget.muteView.isHidden)
		XCTAssertEqual(widget.visibleTextWindow, 92)
		XCTAssertEqual(widget.progressView.frame.width, 92, "the line ends at the text window")
		XCTAssertEqual(widget.muteView.frame.minX, 100)
		XCTAssertLessThanOrEqual(widget.titleLabel.frame.maxX, 92)
		mute.set(false)
		XCTAssertTrue(widget.muteView.isHidden)
		XCTAssertEqual(widget.visibleTextWindow, 116)
	}

	func testMutedAtStartShowsGlyph() {
		mute.isMuted = true
		let widget = activeWidget(.playing(track()))
		XCTAssertFalse(widget.muteView.isHidden)
	}

	// MARK: Text

	func testTitleUppercasedWithFallbackGlyphs() {
		XCTAssertEqual(NowPlayingWidget.displayText("Hello ☃"), "HELLO ?")
		XCTAssertEqual(NowPlayingWidget.displayText("Café 😀!"), "CAFÉ ?!")
		XCTAssertEqual(NowPlayingWidget.displayText(""), "")
		let widget = activeWidget(.playing(track(title: "Hello ☃")))
		XCTAssertEqual(widget.shownTitle, "HELLO ?")
		XCTAssertEqual(widget.shownArtist, "QUEEN")
	}

	func testLongTitleScrollsOnlyWhileActiveAndNeverWithReduceMotion() {
		let long = String(repeating: "Bohemian Rhapsody ", count: 4)
		let widget = activeWidget(.playing(track(title: long)))
		XCTAssertEqual(widget.titleLabel.frame.width, 116)
		XCTAssertTrue(widget.titleLabel.isScrolling)
		setActive(false)
		XCTAssertFalse(widget.titleLabel.isScrolling)

		reduceMotion = true
		let still = activeWidget(.playing(track(title: long)))
		XCTAssertFalse(still.titleLabel.isScrolling)
		widget.titleLabel.pause()
	}

	/// Short text sits at the left of the window, not centred in it.
	func testShortTitleIsLeftAligned() {
		let widget = activeWidget(.playing(track(title: "Hi")))
		XCTAssertEqual(widget.titleLabel.frame.minX, 0)
		XCTAssertLessThan(widget.titleLabel.frame.width, 116)
	}

	// MARK: Pixels

	private func render(_ widget: NowPlayingWidget) throws -> NSBitmapImageRep {
		let view = widget.view!
		view.frame = NSRect(x: 0, y: 0, width: view.fittingSize.width, height: 30)
		view.layoutSubtreeIfNeeded()
		let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.frame.width) * 2, pixelsHigh: 60,
												 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
												 colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0))
		rep.size = view.frame.size
		view.cacheDisplay(in: view.bounds, to: rep)
		return rep
	}

	/// Device rows (top = 0) holding ink of `color` between x0 and x1 pt.
	private func inkRows(_ rep: NSBitmapImageRep, color: PixelColor, x0: CGFloat, x1: CGFloat) -> [Int] {
		var rows = Set<Int>()
		for y in 0..<rep.pixelsHigh {
			for x in Int(x0 * 2)..<min(Int(x1 * 2), rep.pixelsWide) {
				guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { continue }
				let r = Int((c.redComponent * 255).rounded()), g = Int((c.greenComponent * 255).rounded()), b = Int((c.blueComponent * 255).rounded())
				if abs(r - Int(color.red)) <= 2, abs(g - Int(color.green)) <= 2, abs(b - Int(color.blue)) <= 2 {
					rows.insert(y)
				}
			}
		}
		return rows.sorted()
	}

	/// Title and artist keep the row under the baseline: the Q of QUEEN has its tail, and
	/// the cap tops stay at y=2 and y=15 pt.
	func testNowPlayingTextKeepsDescenders() throws {
		XCTAssertEqual(NowPlayingWidget.labelHeight, 12)
		XCTAssertEqual(NowPlayingWidget.titleBottom, 16)
		XCTAssertEqual(NowPlayingWidget.artistBottom, 3)
		let widget = activeWidget(.playing(track(title: "QUIET_RIOT")))
		XCTAssertEqual(widget.titleLabel.frame.minY, 16)
		XCTAssertEqual(widget.artistLabel.frame.minY, 3)
		XCTAssertEqual(widget.titleLabel.frame.height, 12)
		XCTAssertEqual(widget.titleLabel.stringSize.height, 12)
		let rep = try render(widget)
		let title = inkRows(rep, color: Palette.nearWhite, x0: 0, x1: 116)
		let artist = inkRows(rep, color: Palette.lavender, x0: 0, x1: 116)
		XCTAssertEqual(title.first, 4, "title cap top at y=2 pt")
		XCTAssertEqual(title.last, 27, "Q tail and underscore at y=12..14 pt")
		XCTAssertEqual(artist.first, 30, "artist cap top at y=15 pt")
		XCTAssertEqual(artist.last, 53, "QUEEN's Q tail at y=25..27 pt, 1 pt above the line")
	}

	func testCapTopsAndProgressLandOnTheMockup() throws {
		let widget = activeWidget(.playing(track()))
		let rep = try render(widget)
		let title = inkRows(rep, color: Palette.nearWhite, x0: 0, x1: 116)
		let artist = inkRows(rep, color: Palette.lavender, x0: 0, x1: 116)
		XCTAssertEqual(title.first, 4, "title cap top at y=2 pt")
		XCTAssertEqual(title.last, 23)
		XCTAssertEqual(artist.first, 30, "artist cap top at y=15 pt")
		XCTAssertEqual(artist.last, 53, "QUEEN's Q tail sits in the descender row")
		XCTAssertEqual(inkRows(rep, color: Palette.red, x0: 0, x1: 116), [56, 57], "progress at y=28 pt, 1 pt tall")
		XCTAssertEqual(inkRows(rep, color: Palette.hoodShade, x0: 0, x1: 116), [56, 57])
		let glyphs = inkRows(rep, color: Palette.lavender, x0: 124, x1: 186)
		XCTAssertEqual(glyphs.first, 16, "glyph rows y=8..22 pt")
		XCTAssertEqual(glyphs.last, 43)
		// The long title is clipped at the window: past it, near-white is only the pause glyph.
		XCTAssertEqual(inkRows(rep, color: Palette.nearWhite, x0: 116, x1: 186).first, 16)
	}

	func testPausedColours() throws {
		let widget = activeWidget(.paused(track()))
		let rep = try render(widget)
		XCTAssertTrue(inkRows(rep, color: Palette.red, x0: 0, x1: 186).isEmpty, "red only while playing")
		XCTAssertEqual(inkRows(rep, color: Palette.faceShade, x0: 0, x1: 116).last, 57, "dim text and dim fill")
	}

	// MARK: Lifecycle

	func testNothingStartsAtInit() {
		setActive(true)
		let widget = makeWidget()
		source.set(.playing(track()))
		XCTAssertEqual(source.observerCount, 0)
		XCTAssertEqual(mute.observerCount, 0)
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertFalse(widget.titleLabel.isScrolling)
		XCTAssertEqual(widget.view.fittingSize.width, 0)
	}

	/// Customize creates (and the row caches) every allowed widget: one that is not on
	/// the row never starts, even while the row is active.
	func testStartsOnlyWhileActiveAndInAWindow() {
		setActive(true)
		let widget = makeWidget()
		XCTAssertEqual(source.observerCount, 0, "active but not in a window")
		XCTAssertEqual(mute.observerCount, 0)
		putOnScreen(widget)
		XCTAssertEqual(source.observerCount, 1, "in a window and active: starts")
		XCTAssertEqual(mute.observerCount, 1)
		setActive(false)
		XCTAssertEqual(source.observerCount, 0)
		setActive(true)
		XCTAssertEqual(source.observerCount, 1)
		widget.view.removeFromSuperview()
		XCTAssertEqual(source.observerCount, 0, "removed from the window: stops")
		XCTAssertEqual(mute.observerCount, 0)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	/// With the real source, an off-row widget sends no Apple event and asks for no permission.
	func testOffRowWidgetSendsNoAppleEvents() {
		setActive(true)
		let sender = CountingAppleEventSender()
		let spotify = SpotifyNowPlayingSource(scripting: SpotifyAppleEvents(sender: sender, runningPid: { 4242 }),
											  queue: DispatchQueue(label: "test.np"), activity: activity,
											  notificationCenter: NotificationCenter(), distributedCenter: NotificationCenter(),
											  workspaceCenter: NotificationCenter())
		let widget = NowPlayingWidget(source: spotify, muteSource: mute, activity: activity, scheduler: scheduler,
									  reduceMotion: { false }, workspaceCenter: workspace)
		spotify.waitForQueue()
		XCTAssertFalse(spotify.isStarted)
		XCTAssertEqual(sender.events, 0)
		XCTAssertEqual(sender.permissionRequests, 0)
		putOnScreen(widget)
		XCTAssertTrue(spotify.isStarted)
		// A refresh takes two queue hops (claim, then read), so one queue drain can return
		// before the read runs. Wait for the event itself.
		wait(for: [sender.eventSent], timeout: 10)
		XCTAssertGreaterThan(sender.events, 0)
		widget.view.removeFromSuperview()
		XCTAssertFalse(spotify.isStarted)
	}

	/// Hidden labels never keep a scroll timer running.
	func testHiddenLabelsStopScrolling() {
		let long = String(repeating: "Bohemian Rhapsody ", count: 4)
		let widget = activeWidget(.playing(track(title: long)))
		XCTAssertTrue(widget.titleLabel.isScrolling)
		for state in [NowPlayingState.unavailable, .notPermitted, .stopped] {
			source.set(.playing(track(title: long)))
			XCTAssertTrue(widget.titleLabel.isScrolling)
			source.set(state)
			XCTAssertFalse(widget.titleLabel.isScrolling, "\(state)")
			XCTAssertFalse(widget.artistLabel.isScrolling, "\(state)")
		}
		// Restarting with nothing to show leaves them still too.
		setActive(false)
		setActive(true)
		XCTAssertFalse(widget.titleLabel.isScrolling)
	}

	func testProgressRedrawsOnlyWhenTheFillMoves() {
		let line = NowPlayingProgressView(frame: NSRect(x: 0, y: 0, width: 116, height: 1))
		let start = line.invalidations
		line.fraction = 0.5
		XCTAssertEqual(line.invalidations, start + 1)
		line.fraction = 0.5 + 0.2 / 116   // same 2 pt step
		XCTAssertEqual(line.invalidations, start + 1)
		line.fraction = 0.6
		XCTAssertEqual(line.invalidations, start + 2)
		line.isLive = true
		XCTAssertEqual(line.invalidations, start + 3)
	}

	func testDeinitCancelsEverything() {
		var widget: NowPlayingWidget? = activeWidget(.playing(track()))
		XCTAssertEqual(source.observerCount, 1)
		weak var weakWidget = widget
		widget = nil
		XCTAssertNil(weakWidget)
		XCTAssertEqual(source.observerCount, 0)
		XCTAssertEqual(mute.observerCount, 0)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testRegisteredWithLabelAndPriority() throws {
		let info = try XCTUnwrap(BuiltInWidgets.all.first { $0.bundleIdentifier == "com.garycharbel.touchbar-customizations.now-playing" })
		XCTAssertEqual(info.name, "Now Playing")
		XCTAssertEqual(info.visibilityPriority, .low)
		XCTAssertTrue(info.principalClass == NowPlayingWidget.self)
		XCTAssertEqual(BuiltInWidgets.nowPlayingIdentifier, "com.garycharbel.touchbar-customizations.now-playing")
	}

	// MARK: Covers

	private func coverTrack(_ id: String = "spotify:track:a") -> NowPlayingTrack {
		return NowPlayingTrack(id: id, title: "Bohemian Rhapsody", artist: "Queen", album: "A Night at the Opera",
							   artworkURL: "https://i.scdn.co/image/" + id, duration: 354, position: 10)
	}

	private func trackChanged(_ track: NowPlayingTrack) {
		center.post(name: .nowPlayingTrackDidChange, object: track)
	}

	/// A stand-in cover (half black, half white), not real artwork.
	private func stubCover() -> CGImage {
		return CoverPixelatorTests.image(side: 30) { x, _ in x < 15 ? (0, 0, 0) : (255, 255, 255) }
	}

	func testCoverHasAccessibilityLabel() {
		coversOn = true
		let widget = activeWidget(.playing(coverTrack()))
		XCTAssertEqual(widget.coverView.accessibilityLabel(), "Album cover")
		XCTAssertFalse(widget.coverView.isHidden)
		XCTAssertEqual(widget.coverView.frame, NSRect(x: 0, y: 0, width: 30, height: 30))
		XCTAssertEqual(widget.coverView.pointsPerPixel, 2)
		XCTAssertTrue(widget.contentViews.contains(widget.coverView))
	}

	func testCoverFetchedOnlyOnTrackChange() {
		coversOn = true
		let widget = activeWidget(.playing(coverTrack()))
		XCTAssertTrue(covers.requests.isEmpty, "showing a track is not a fetch")
		trackChanged(coverTrack())
		XCTAssertEqual(covers.requests.map(\.id), ["spotify:track:a"])
		// Pause, play again, a seek: the same track, no new fetch.
		source.set(.paused(coverTrack()))
		source.set(.playing(coverTrack()))
		source.set(.playing(NowPlayingTrack(id: "spotify:track:a", title: "Bohemian Rhapsody", artist: "Queen",
											album: "A Night at the Opera", artworkURL: "https://i.scdn.co/image/spotify:track:a",
											duration: 354, position: 100)))
		XCTAssertEqual(covers.requests.count, 1)
		trackChanged(coverTrack("spotify:track:b"))
		XCTAssertEqual(covers.requests.map(\.id), ["spotify:track:a", "spotify:track:b"])
		_ = widget
	}

	func testNoCoverFetchWhileOffTheRowOrInactive() {
		coversOn = true
		let widget = makeWidget()
		setActive(true)
		trackChanged(coverTrack())
		XCTAssertTrue(covers.requests.isEmpty, "not in a window")
		putOnScreen(widget)
		setActive(false)
		trackChanged(coverTrack())
		XCTAssertTrue(covers.requests.isEmpty, "row inactive")
		setActive(true)
		trackChanged(coverTrack())
		XCTAssertEqual(covers.requests.count, 1)
	}

	func testNoCoverWhileSwitchOff() {
		let widget = activeWidget(.playing(coverTrack()))
		trackChanged(coverTrack())
		XCTAssertTrue(covers.requests.isEmpty)
		XCTAssertTrue(widget.coverView.isHidden)
		XCTAssertNil(widget.coverView.image)
		XCTAssertEqual(widget.view.fittingSize.width, 186)
		XCTAssertEqual(widget.titleLabel.frame.minX, 0)
	}

	func testPlaceholderUntilTheCoverArrives() {
		coversOn = true
		let widget = activeWidget(.playing(coverTrack()))
		XCTAssertTrue(widget.coverView.image === CoverPixelator.placeholder, "no cover yet")
		trackChanged(coverTrack())
		XCTAssertTrue(widget.coverView.image === CoverPixelator.placeholder, "loading")
		let cover = stubCover()
		covers.answer(cover)
		XCTAssertTrue(widget.coverView.image === cover)
		// A failed fetch keeps the placeholder; the width never changes.
		source.set(.playing(coverTrack("spotify:track:b")))
		trackChanged(coverTrack("spotify:track:b"))
		covers.answer(nil)
		XCTAssertTrue(widget.coverView.image === CoverPixelator.placeholder)
		XCTAssertEqual(widget.view.fittingSize.width, 222)
	}

	/// An answer for a track that is no longer playing is not shown.
	func testLateCoverForAnOldTrackIsIgnored() {
		coversOn = true
		let widget = activeWidget(.playing(coverTrack()))
		trackChanged(coverTrack())
		source.set(.playing(coverTrack("spotify:track:b")))
		covers.answer(stubCover())
		XCTAssertTrue(widget.coverView.image === CoverPixelator.placeholder)
	}

	func testCachedCoverShownWithoutFetch() {
		coversOn = true
		let cover = stubCover()
		covers.cache["spotify:track:a"] = cover
		let widget = activeWidget(.playing(coverTrack()))
		XCTAssertTrue(widget.coverView.image === cover)
		XCTAssertTrue(covers.requests.isEmpty)
	}

	func testWidthAndLayoutWithCovers() {
		coversOn = true
		let widget = activeWidget(.playing(coverTrack()))
		XCTAssertEqual(widget.view.fittingSize.width, 222)
		XCTAssertEqual(widget.titleLabel.frame.minX, 36)
		XCTAssertEqual(widget.progressView.frame.minX, 36)
		XCTAssertEqual(widget.progressView.frame.width, 116)
		XCTAssertEqual([widget.previousButton, widget.playPauseButton, widget.nextButton].map(\.frame.minX), [152, 179, 203])
		XCTAssertEqual(widget.nextButton.frame.maxX, 222)
		XCTAssertEqual(NowPlayingWidget.width(textWindow: 116, coversOn: true), 222)
		XCTAssertEqual(NowPlayingWidget.width(textWindow: 100, coversOn: true), 206)
		XCTAssertEqual(NowPlayingWidget.width(textWindow: 116, coversOn: false), 186)
	}

	/// Eight Launcher apps with covers on: the 100 pt text window.
	func testEightLauncherAppsNarrowTheWindow() {
		coversOn = true
		launcherApps = 8
		let widget = activeWidget(.playing(coverTrack()))
		XCTAssertEqual(widget.view.fittingSize.width, 206)
		XCTAssertEqual(widget.progressView.frame.width, 100)
		XCTAssertEqual(widget.nextButton.frame.maxX, 206)
		coversOn = false
		let plain = activeWidget(.playing(coverTrack()))
		XCTAssertEqual(plain.view.fittingSize.width, 170, "covers off: 100 pt too")
	}

	/// The Preferences switch and the Launcher list take effect without a new widget.
	func testCoverSwitchAndLauncherChangesApplyLive() {
		let widget = activeWidget(.playing(coverTrack()))
		XCTAssertEqual(widget.view.fittingSize.width, 186)
		coversOn = true
		center.post(name: .spotifyCoversDidChange, object: nil)
		XCTAssertEqual(widget.view.fittingSize.width, 222)
		XCTAssertFalse(widget.coverView.isHidden)
		launcherApps = 8
		center.post(name: .launcherAppsDidChange, object: nil)
		XCTAssertEqual(widget.view.fittingSize.width, 206)
		coversOn = false
		center.post(name: .spotifyCoversDidChange, object: nil)
		XCTAssertEqual(widget.view.fittingSize.width, 170)
		XCTAssertTrue(widget.coverView.isHidden)
		XCTAssertNil(widget.coverView.image)
	}

	func testCoverHiddenWhenNothingPlays() {
		coversOn = true
		let widget = activeWidget(.playing(coverTrack()))
		source.set(.stopped)
		XCTAssertTrue(widget.coverView.isHidden)
		XCTAssertEqual(widget.view.fittingSize.width, 0)
		source.set(.notPermitted)
		XCTAssertTrue(widget.coverView.isHidden)
		XCTAssertEqual(widget.view.fittingSize.width, 58)
	}

}
