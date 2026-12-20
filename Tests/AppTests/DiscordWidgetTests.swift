//
//  DiscordWidgetTests.swift
//  AppTests
//
//  The Discord widget on the row: widths by state, colours (red only for
//  the live mic, a near-white badge), labels, taps. Fakes only: no real Discord,
//  Dock or Accessibility.
//

import Combine
import XCTest
@testable import TouchbarCustomizations

/// Records the toggles the widget asks for.
private final class FakeToggler: DiscordToggling {
	private(set) var toggled: [DiscordButtonKind] = []
	func toggle(_ kind: DiscordButtonKind) {
		toggled.append(kind)
	}
}

/// A Dock with one Discord item whose badge label tests set.
private final class FakeDock: DockBadgeReading {
	var trusted = true
	var label: String?
	private let item = NSObject()
	func isTrusted() -> Bool { trusted }
	func findDiscordDockItem() -> DockItemRef? { DockItemRef(element: item) }
	func statusLabel(of item: DockItemRef) -> DockLabelRead { .label(label) }
	func observeDestroyed(_ item: DockItemRef, _ onDestroyed: @escaping () -> Void) -> AnyCancellable? { nil }
}

final class DiscordWidgetTests: XCTestCase {

	private let pid: pid_t = 4242
	/// The badge's default poll interval.
	private let badgeIntervalMs = 5000
	private let inCallLive = ["Turn On Camera", "Mute", "Deafen", "Disconnect"]
	private let inCallMutedDeafened = ["Turn On Camera", "Unmute", "Undeafen", "Disconnect"]

	private var reader: FakeAXReader!
	private var processes: FakeDiscordProcesses!
	private var scheduler: FakeBuddyScheduler!
	private var activity: RowActivity!
	private var dock: FakeDock!
	private var locator: FakeAppLocator!
	private var running: FakeRunningApps!
	private var toggler: FakeToggler!
	private var row: DiscordFunctionRow!
	private var badge: DiscordUnreadBadge!
	private var windows: [NSWindow] = []
	// Voice status.
	private var voiceOn = false
	private var layout = LayoutStyle.fullWidth
	private var reduceMotion = false
	private var center = NotificationCenter()
	private var session: DiscordRPCSession?
	private var voiceTransports: [FakeDiscordTransport] = []
	private var voiceStore = FakeTokenStore()

	override func setUp() {
		super.setUp()
		reader = FakeAXReader()
		processes = FakeDiscordProcesses()
		scheduler = FakeBuddyScheduler()
		activity = RowActivity(notificationCenter: NotificationCenter())
		dock = FakeDock()
		locator = FakeAppLocator()
		locator.urls[DiscordLauncher.bundleIdentifier] = URL(fileURLWithPath: "/Applications/Discord.app")
		running = FakeRunningApps()
		toggler = FakeToggler()
	}

	override func tearDown() {
		windows.forEach { $0.close() }
		windows = []
		super.tearDown()
	}

	/// Discord running with `labels` on its Touch Bar row.
	private func makeWidget(labels: [String]? = nil, onRow: Bool = true) -> DiscordWidget {
		if let labels {
			reader.rows[pid] = labels
			processes.pids = [pid]
		}
		row = DiscordFunctionRow(reader: reader, workspace: processes, activity: activity,
								 scheduler: scheduler, readQueue: nil)
		badge = DiscordUnreadBadge(reader: dock, activity: activity, scheduler: scheduler,
								   workspace: processes, readQueue: nil)
		let widget = DiscordWidget(row: row, toggler: toggler, badge: badge,
								   launcher: DiscordLauncher(locator: locator, running: running),
								   reader: reader, activity: activity, scheduler: scheduler,
								   session: session ?? DiscordRPCSession.shared,
								   voiceEnabled: { [unowned self] in self.voiceOn },
								   layoutStyle: { [unowned self] in self.layout },
								   reduceMotion: { [unowned self] in self.reduceMotion },
								   notificationCenter: center, accessibilityCenter: center)
		scheduler.advance(by: 0)
		if labels != nil && onRow {
			placeOnRow(widget)
		}
		return widget
	}

	/// Puts the widget's view in a window (on the row) with the row active, so the badge polls.
	private func placeOnRow(_ widget: DiscordWidget) {
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 30), styleMask: [.borderless],
							  backing: .buffered, defer: true)
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(widget.view)
		windows.append(window)
		activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: true)
		scheduler.advance(by: 0)
	}

	private func reread(_ labels: [String]) {
		reader.rows[pid] = labels
		reader.emit(pid: pid, role: "AXButton")
		scheduler.advance(by: DiscordFunctionRow.minReadGapMs)
	}

	func testNotInstalledTakesNoRoom() {
		locator.urls = [:]
		let widget = makeWidget(labels: inCallLive)
		XCTAssertEqual(widget.width, 0)
		XCTAssertTrue(widget.iconButton.isHidden)
		XCTAssertTrue(widget.micButton.isHidden)
		XCTAssertTrue(widget.soundButton.isHidden)
		placeOnRow(widget)
		XCTAssertFalse(badge.isOnRow, "nothing polls for a Discord that isn't there")
	}

	func testNotInCallShowsIconOnly() {
		let notRunning = makeWidget()
		XCTAssertEqual(notRunning.width, 28)
		XCTAssertFalse(notRunning.iconButton.isHidden)
		XCTAssertTrue(notRunning.micButton.isHidden)
		XCTAssertTrue(notRunning.soundButton.isHidden)

		setUpFresh()
		let runningNoCall = makeWidget(labels: [])
		XCTAssertEqual(runningNoCall.width, 28)
		XCTAssertTrue(runningNoCall.micButton.isHidden)
	}

	func testInCallIs84pt() {
		let widget = makeWidget(labels: inCallLive)
		XCTAssertEqual(widget.width, 84)
		XCTAssertFalse(widget.micButton.isHidden)
		XCTAssertFalse(widget.soundButton.isHidden)
		// Icon slot 0-28 with the icon in its top 28 pt (as the Launcher's, R10:
		// y 2-30 from the bottom), mic hit 30-56 with the glyph centred in its 22 pt cell
		// (glyph 36-54), headphones cell 62-84 (glyph 66-80), glyphs at y 8-22.
		XCTAssertEqual(widget.iconButton.frame, NSRect(x: 0, y: 0, width: 28, height: 30))
		XCTAssertEqual(widget.iconButton.iconView.frame, NSRect(x: 0, y: 2, width: 28, height: 28))
		XCTAssertTrue(widget.micButton.isEnabled)
		XCTAssertTrue(widget.soundButton.isEnabled)
		XCTAssertEqual(widget.micButton.frame, NSRect(x: 30, y: 0, width: 26, height: 30))
		XCTAssertEqual(widget.soundButton.frame, NSRect(x: 62, y: 0, width: 22, height: 30))
		XCTAssertEqual(widget.micButton.convert(widget.micButton.glyphView.frame, to: widget.view),
					   NSRect(x: 36, y: 8, width: 18, height: 14))
		XCTAssertEqual(widget.soundButton.convert(widget.soundButton.glyphView.frame, to: widget.view),
					   NSRect(x: 66, y: 8, width: 14, height: 14))

		reread([])
		scheduler.advance(by: DiscordFunctionRow.missingRowGraceMs)
		XCTAssertEqual(widget.width, 28, "the call ended")
	}

	func testUnknownStateIsDimAndKeepsItsRoom() {
		let widget = makeWidget(labels: ["Disconnect", "Stummschalten", "Ton aus"])
		XCTAssertEqual(widget.width, 84)
		XCTAssertFalse(widget.micButton.isEnabled, "inert while unknown, for VoiceOver too")
		XCTAssertFalse(widget.soundButton.isEnabled)
		XCTAssertEqual(widget.micButton.colors, [Palette.hood])
		XCTAssertEqual(widget.soundButton.colors, [Palette.hood])
	}

	func testNoAccessibilityHidesButtons() {
		reader.trusted = false
		dock.trusted = false
		let widget = makeWidget(labels: inCallLive)
		placeOnRow(widget)
		XCTAssertEqual(widget.width, 28)
		XCTAssertFalse(widget.iconButton.isHidden, "the icon still opens Discord")
		XCTAssertTrue(widget.micButton.isHidden)
		XCTAssertTrue(widget.soundButton.isHidden)
		XCTAssertTrue(widget.badgeView.isHidden)
		widget.iconTapped()
		XCTAssertEqual(locator.opened.count, 1)
	}

	func testMicRedOnlyWhenLive() {
		let widget = makeWidget(labels: inCallLive)
		XCTAssertEqual(widget.micButton.colors, [Palette.red])
		reread(inCallMutedDeafened)
		XCTAssertFalse(widget.micButton.colors.contains(Palette.red))
		XCTAssertEqual(widget.micButton.colors, [Palette.lavender, Palette.nearWhite], "slashed mic")
		XCTAssertEqual(widget.soundButton.colors, [Palette.lavender, Palette.nearWhite], "slashed headphones")
		reread(inCallLive)
		XCTAssertEqual(widget.soundButton.colors, [Palette.lavender])
	}

	func testBadgeIsNearWhite() {
		dock.label = "3"
		let widget = makeWidget(labels: [])
		placeOnRow(widget)
		XCTAssertTrue(badge.isOnRow)
		XCTAssertFalse(widget.badgeView.isHidden)
		XCTAssertEqual(widget.badgeText, "3")
		XCTAssertEqual(widget.badgeColors, [Palette.outline, Palette.nearWhite], "near-white with an outline ring")
		XCTAssertEqual(widget.badgeView.frame.size, NSSize(width: 10, height: 14))

		dock.label = "•"
		scheduler.advance(by: badgeIntervalMs)
		XCTAssertNil(widget.badgeText)
		XCTAssertFalse(widget.badgeView.isHidden)
		XCTAssertEqual(widget.badgeView.frame.size, NSSize(width: 8, height: 8), "the 2x2 px dot with its ring")
		// Top-right corner of the icon, flush with its top.
		XCTAssertEqual(widget.badgeView.frame.maxX, 28)
		XCTAssertEqual(widget.badgeView.frame.maxY, 30)

		dock.label = nil
		scheduler.advance(by: badgeIntervalMs)
		XCTAssertTrue(widget.badgeView.isHidden)
	}

	func testBadgeShowsNinePlus() {
		dock.label = "99+"
		let widget = makeWidget(labels: [])
		placeOnRow(widget)
		XCTAssertEqual(widget.badgeText, "9+")
		XCTAssertEqual(widget.badgeView.frame.size, NSSize(width: 18, height: 14))
		dock.label = "12"
		scheduler.advance(by: badgeIntervalMs)
		XCTAssertEqual(widget.badgeText, "9+")
	}

	func testRowObservesOnlyWhileWidgetIsOnRow() {
		let widget = makeWidget(labels: inCallLive, onRow: false)
		XCTAssertFalse(row.isOnRow)
		XCTAssertEqual(row.observerCount, 0, "an off-row instance never observes")
		placeOnRow(widget)
		XCTAssertTrue(row.isOnRow)
		XCTAssertEqual(row.observerCount, 1)
		XCTAssertTrue(row.isPolling)
		widget.view.removeFromSuperview()
		XCTAssertFalse(row.isOnRow)
		XCTAssertEqual(row.observerCount, 0)
		XCTAssertFalse(row.isPolling)
	}

	func testInstallingDiscordWhileRunningIsNoticed() {
		locator.urls[DiscordLauncher.bundleIdentifier] = nil
		let widget = makeWidget()
		placeOnRow(widget)
		XCTAssertEqual(widget.width, 0)
		XCTAssertFalse(badge.isOnRow)

		locator.urls[DiscordLauncher.bundleIdentifier] = URL(fileURLWithPath: "/Applications/Discord.app")
		processes.launch(pid)
		XCTAssertEqual(widget.width, DiscordWidget.iconSlot)
		XCTAssertTrue(badge.isOnRow)
		XCTAssertTrue(row.isOnRow)

		locator.urls[DiscordLauncher.bundleIdentifier] = nil
		processes.quitAll()
		XCTAssertEqual(widget.width, 0)
		XCTAssertFalse(badge.isOnRow)
		XCTAssertFalse(row.isOnRow)
	}

	func testBadgePollsOnlyWhileOnRow() {
		let widget = makeWidget(labels: [], onRow: false)
		XCTAssertFalse(badge.isOnRow)
		placeOnRow(widget)
		XCTAssertTrue(badge.isOnRow)
		widget.view.removeFromSuperview()
		XCTAssertFalse(badge.isOnRow)
	}

	func testNoOtherRed() {
		var seen: [PixelColor] = []
		let states: [[String]] = [inCallMutedDeafened, ["Disconnect", "x", "y"], [], ["Unmute", "Deafen", "Disconnect"]]
		for labels in states {
			setUpFresh()
			dock.label = "7"
			let widget = makeWidget(labels: labels)
			placeOnRow(widget)
			seen += widget.micButton.colors + widget.soundButton.colors + widget.badgeColors
		}
		// The live mic is the one red, and only in a call.
		setUpFresh()
		let live = makeWidget(labels: inCallLive)
		seen += live.soundButton.colors + live.badgeColors
		XCTAssertFalse(seen.contains(Palette.red))
		XCTAssertFalse(seen.contains(Palette.glow))
	}

	func testTouchFeedbackIsNearWhiteFor150ms() {
		let widget = makeWidget(labels: inCallLive)
		widget.micTapped()
		XCTAssertEqual(widget.micButton.colors, [Palette.nearWhite])
		scheduler.advance(by: 149)
		XCTAssertEqual(widget.micButton.colors, [Palette.nearWhite])
		scheduler.advance(by: 1)
		XCTAssertEqual(widget.micButton.colors, [Palette.red], "back to what Discord says, unchanged")
	}

	/// The flash recolours what Discord says to near-white, and the slash stays readable.
	func testFeedbackKeepsTheSlash() {
		let widget = makeWidget(labels: inCallMutedDeafened)
		let micRows = widget.micButton.layers.map(\.rows)
		let soundRows = widget.soundButton.layers.map(\.rows)
		widget.micTapped()
		XCTAssertEqual(widget.micButton.layers.map(\.rows), micRows, "same shape, slash included")
		XCTAssertEqual(widget.micButton.colors, [Palette.nearWhite, Palette.hood])
		scheduler.advance(by: 150)
		XCTAssertEqual(widget.micButton.colors, [Palette.lavender, Palette.nearWhite])
		widget.soundTapped()
		XCTAssertEqual(widget.soundButton.layers.map(\.rows), soundRows)
		XCTAssertEqual(widget.soundButton.colors, [Palette.nearWhite, Palette.hood])
		scheduler.advance(by: 150)
		XCTAssertEqual(widget.soundButton.colors, [Palette.lavender, Palette.nearWhite])
	}

	func testNoFeedbackWhenUnknown() {
		let widget = makeWidget(labels: ["Disconnect", "Stummschalten", "Ton aus"])
		let pendingBefore = scheduler.pendingCount
		widget.micTapped()
		widget.soundTapped()
		XCTAssertEqual(widget.micButton.colors, [Palette.hood])
		XCTAssertEqual(widget.soundButton.colors, [Palette.hood])
		XCTAssertEqual(scheduler.pendingCount, pendingBefore, "a tap schedules nothing")
	}

	/// Feedback on touch-down; the action still runs on lift.
	func testFeedbackStartsOnTouchDown() {
		let widget = makeWidget(labels: inCallLive)
		widget.micButton.onTouchDown?()
		XCTAssertEqual(widget.micButton.colors, [Palette.nearWhite])
		XCTAssertTrue(toggler.toggled.isEmpty, "touch-down only recolours")
		widget.soundButton.onTouchDown?()
		XCTAssertEqual(widget.soundButton.colors, [Palette.nearWhite])
		XCTAssertTrue(toggler.toggled.isEmpty)
	}

	func testAccessibilityRevokedHidesButtonsAndBadge() {
		dock.label = "3"
		let widget = makeWidget(labels: inCallLive)
		placeOnRow(widget)
		XCTAssertEqual(widget.width, 84)
		XCTAssertFalse(widget.badgeView.isHidden)

		reader.trusted = false
		dock.trusted = false
		scheduler.advance(by: DiscordFunctionRow.pollIntervalMs)
		XCTAssertEqual(widget.width, 28)
		XCTAssertTrue(widget.micButton.isHidden)
		XCTAssertTrue(widget.soundButton.isHidden)
		XCTAssertTrue(widget.badgeView.isHidden)

		reader.trusted = true
		dock.trusted = true
		scheduler.advance(by: DiscordFunctionRow.pollIntervalMs)
		scheduler.advance(by: DiscordFunctionRow.minReadGapMs)
		XCTAssertEqual(widget.width, 84)
		XCTAssertFalse(widget.micButton.isHidden)
		XCTAssertFalse(widget.badgeView.isHidden)
	}

	/// The icon dims while touched, as the Launcher's icons do; the badge doesn't.
	func testIconDimsWhileTouched() {
		dock.label = "3"
		let widget = makeWidget()
		placeOnRow(widget)
		widget.iconButton.isHighlighted = true
		XCTAssertEqual(widget.iconButton.iconView.alphaValue, 0.6, accuracy: 0.001)
		XCTAssertEqual(widget.iconButton.badgeView.alphaValue, 1)
		widget.iconButton.isHighlighted = false
		XCTAssertEqual(widget.iconButton.iconView.alphaValue, 1)
	}

	/// Every drawn pixel is exactly a Palette colour (no colour-space drift), as the
	/// other widgets' glyphs.
	func testGlyphPixelsAreExactPaletteColours() throws {
		let cases: [([DiscordGlyphs.Layer], Set<UInt32>)] = [
			(DiscordGlyphs.mic(Palette.red), [0xff2e3a]),
			(DiscordGlyphs.mutedMic, [0xbbaaf5, 0xf4f0ff]),
			(DiscordGlyphs.deafenedHeadphones, [0xbbaaf5, 0xf4f0ff]),
			(DiscordGlyphs.headphones(Palette.hood), [0x5a3fb0]),
			(DiscordGlyphs.badge(text: "9+"), [0x140a2a, 0xf4f0ff])
		]
		for (layers, expected) in cases {
			let image = DiscordGlyphs.image(layers)
			let rep = try XCTUnwrap(image.representations.first as? NSBitmapImageRep, "one bitmap, written once")
			XCTAssertEqual(rep.pixelsWide, Int(image.size.width) * 2)
			var seen = Set<UInt32>()
			let data = try XCTUnwrap(rep.bitmapData)
			for i in 0..<(rep.pixelsWide * rep.pixelsHigh) where data[i * 4 + 3] > 0 {
				XCTAssertEqual(data[i * 4 + 3], 255)
				seen.insert(UInt32(data[i * 4]) << 16 | UInt32(data[i * 4 + 1]) << 8 | UInt32(data[i * 4 + 2]))
			}
			XCTAssertEqual(seen, expected)
		}
	}

	/// The mic's 2 px slash runs at a straight 45°, one pixel per row, inside the glyph.
	func testMicSlashIsStraight() {
		XCTAssertEqual(DiscordGlyphs.micSlashLeftEdges, [7, 6, 5, 4, 3, 2, 1])
		let strike = DiscordGlyphs.mutedMic[1].rows
		for (row, line) in strike.enumerated() {
			let cells = line.enumerated().filter { $0.element == "#" }.map(\.offset)
			XCTAssertEqual(cells, [7 - row, 8 - row])
		}
	}

	func testTapsOnlyAskTheToggler() {
		let widget = makeWidget(labels: inCallLive)
		widget.micTapped()
		widget.soundTapped()
		XCTAssertEqual(toggler.toggled, [.mute, .deafen])
		XCTAssertEqual(row.state, DiscordVoiceState(inCall: true, mic: .live, sound: .on), "never optimistic")
		XCTAssertTrue(reader.pressed.isEmpty)
	}

	func testAccessibilityLabelsAndValues() {
		dock.label = "3"
		let widget = makeWidget(labels: inCallLive)
		placeOnRow(widget)
		XCTAssertEqual(widget.customizationLabel, "Discord")
		XCTAssertEqual(widget.view.accessibilityLabel(), "Discord")
		XCTAssertEqual(widget.iconButton.accessibilityLabel(), "Open Discord")
		XCTAssertEqual(widget.iconButton.accessibilityValue() as? String, "3 mentions")
		XCTAssertEqual(widget.micButton.accessibilityLabel(), "Discord microphone")
		XCTAssertEqual(widget.micButton.accessibilityValue() as? String, "on")
		XCTAssertEqual(widget.soundButton.accessibilityLabel(), "Discord sound")
		XCTAssertEqual(widget.soundButton.accessibilityValue() as? String, "on")

		reread(inCallMutedDeafened)
		XCTAssertEqual(widget.micButton.accessibilityValue() as? String, "muted")
		XCTAssertEqual(widget.soundButton.accessibilityValue() as? String, "deafened")
		reread(["Disconnect", "Stummschalten", "Ton aus"])
		XCTAssertEqual(widget.micButton.accessibilityValue() as? String, "unknown")
		XCTAssertEqual(widget.soundButton.accessibilityValue() as? String, "unknown")

		dock.label = "1"
		scheduler.advance(by: badgeIntervalMs)
		XCTAssertEqual(widget.iconButton.accessibilityValue() as? String, "1 mention")
		dock.label = "•"
		scheduler.advance(by: badgeIntervalMs)
		XCTAssertEqual(widget.iconButton.accessibilityValue() as? String, "unread messages")
		dock.label = nil
		scheduler.advance(by: badgeIntervalMs)
		XCTAssertNil(widget.iconButton.accessibilityValue() as? String)
	}

	func testIconTapOpensOrActivates() {
		let widget = makeWidget()
		widget.iconTapped()
		XCTAssertEqual(locator.opened, [URL(fileURLWithPath: "/Applications/Discord.app")])
		running.running = [DiscordLauncher.bundleIdentifier]
		widget.iconTapped()
		XCTAssertEqual(running.activated, [DiscordLauncher.bundleIdentifier])
		XCTAssertEqual(locator.opened.count, 1)
	}

	/// Resets every fake for a second case inside one test.
	private func setUpFresh() {
		windows.forEach { $0.close() }
		windows = []
		reader = FakeAXReader()
		processes = FakeDiscordProcesses()
		scheduler = FakeBuddyScheduler()
		activity = RowActivity(notificationCenter: NotificationCenter())
		dock = FakeDock()
		locator = FakeAppLocator()
		locator.urls[DiscordLauncher.bundleIdentifier] = URL(fileURLWithPath: "/Applications/Discord.app")
		running = FakeRunningApps()
		toggler = FakeToggler()
	}


	// MARK: Voice status

	/// A session over fake transports, signed in with a stored token.
	private func makeVoiceSession() -> DiscordRPCSession {
		voiceStore = FakeTokenStore(DiscordTokens(accessToken: "A", refreshToken: "R", expiresAt: .distantFuture))
		let session = DiscordRPCSession(
			makeTransport: { [unowned self] in
				let transport = FakeDiscordTransport()
				self.voiceTransports.append(transport)
				return transport
			},
			exchange: FakeTokenExchange(), tokenStore: voiceStore,
			isEnabled: { [unowned self] in self.voiceOn },
			clientID: { "1234567890123456789" }, redirectURI: { "" }, notificationCenter: center)
		self.session = session
		return session
	}

	func testStatusOnlyInFullWidth() {
		voiceOn = true
		let widget = makeWidget(labels: inCallLive)
		XCTAssertEqual(DiscordWidget.voiceStatusWidth, 190)
		XCTAssertEqual(widget.width, 190)
		XCTAssertFalse(widget.voiceView.isHidden)
		XCTAssertEqual(widget.voiceView.frame, NSRect(x: 90, y: 0, width: 100, height: 30))
		widget.voiceStatus.handle(.channel(id: "C1", name: "General", members: [:]))
		scheduler.advance(by: 200)
		XCTAssertEqual(widget.voiceText, "GENERAL")
		XCTAssertEqual(widget.voiceView.accessibilityLabel(), "Discord voice channel")
		XCTAssertEqual(widget.voiceView.accessibilityValue() as? String, "General")

		layout = .withControlStrip
		center.post(name: .shouldReloadRow, object: nil)
		XCTAssertEqual(widget.width, 84)
		XCTAssertTrue(widget.voiceView.isHidden)

		layout = .fullWidth
		voiceOn = false
		center.post(name: .discordVoiceStatusDidChange, object: nil)
		XCTAssertEqual(widget.width, 84)
		XCTAssertTrue(widget.voiceView.isHidden)

		// Out of a call: the icon alone, whatever the switch says.
		voiceOn = true
		setUpFresh()
		let notInCall = makeWidget(labels: [])
		XCTAssertEqual(notInCall.width, 28)
		XCTAssertTrue(notInCall.voiceView.isHidden)
	}

	func testReduceMotionTruncatesInsteadOfScrolling() {
		voiceOn = true
		let long = "A VERY LONG VOICE CHANNEL NAME THAT DOES NOT FIT"
		let widget = makeWidget(labels: inCallLive)
		placeOnRow(widget)
		widget.voiceStatus.handle(.channel(id: "C1", name: long, members: [:]))
		scheduler.advance(by: 200)
		XCTAssertEqual(widget.voiceText, long)
		XCTAssertGreaterThan(widget.voiceLabel.stringSize.width, DiscordWidget.voiceTextWidth)

		setUpFresh()
		voiceOn = true
		reduceMotion = true
		let still = makeWidget(labels: inCallLive)
		placeOnRow(still)
		still.voiceStatus.handle(.channel(id: "C1", name: long, members: [:]))
		scheduler.advance(by: 200)
		XCTAssertFalse(still.voiceLabel.isScrolling)
		XCTAssertLessThanOrEqual(still.voiceLabel.stringSize.width, DiscordWidget.voiceTextWidth)
		XCTAssertTrue(still.voiceText?.hasSuffix("...") == true)
		XCTAssertTrue(long.hasPrefix(String(still.voiceText?.dropLast(3) ?? "")))
	}

	func testSpeakingDotIsTheOnlyNewRed() {
		voiceOn = true
		let widget = makeWidget(labels: ["Turn On Camera", "Unmute", "Deafen", "Disconnect"])
		widget.voiceStatus.handle(.channel(id: "C1", name: "General", members: ["U1": "Gee"]))
		scheduler.advance(by: 200)
		XCTAssertTrue(widget.voiceDot.isHidden)
		XCTAssertEqual(widget.voiceColors, [Palette.lavender])
		XCTAssertFalse(widget.micButton.colors.contains(Palette.red), "muted: no red mic")

		widget.voiceStatus.handle(.speakingStarted(userID: "U1"))
		scheduler.advance(by: 200)
		XCTAssertEqual(widget.voiceText, "GEE")
		XCTAssertFalse(widget.voiceDot.isHidden)
		XCTAssertEqual(widget.voiceColors, [Palette.red, Palette.nearWhite])
		XCTAssertEqual(widget.voiceView.accessibilityValue() as? String, "General, Gee speaking")

		widget.voiceStatus.handle(.speakingStopped(userID: "U1"))
		scheduler.advance(by: 200)
		XCTAssertTrue(widget.voiceDot.isHidden, "the dot goes with the speaking; the name stays 1 s")
		XCTAssertEqual(widget.voiceText, "GEE")
		XCTAssertEqual(widget.voiceColors, [Palette.nearWhite])
		scheduler.advance(by: 1000)
		XCTAssertEqual(widget.voiceText, "GENERAL")
	}

	/// Two widgets at once (the palette, or the old row during a reload): the one off the row
	/// neither takes the events nor stops the session, not even when it goes away.
	func testWidgetOffTheRowLeavesTheSessionAlone() throws {
		_ = makeVoiceSession()
		voiceOn = true
		let onRow = makeWidget(labels: inCallLive)
		placeOnRow(onRow)
		var offRow: DiscordWidget? = makeWidget(labels: inCallLive)
		XCTAssertNotNil(offRow)
		XCTAssertEqual(voiceTransports.count, 1)
		let transport = try XCTUnwrap(voiceTransports.last)
		center.post(name: .discordVoiceStatusDidChange, object: nil)
		center.post(name: .shouldReloadRow, object: nil)
		XCTAssertTrue(transport.isOpen, "a widget off the row does not stop the session")
		XCTAssertEqual(voiceTransports.count, 1)

		transport.ready()
		transport.reply(to: "AUTHENTICATE", data: ["user": ["id": "1"]])
		transport.reply(to: "GET_SELECTED_VOICE_CHANNEL", data: ["id": "C1", "name": "General", "voice_states": []])
		scheduler.advance(by: 200)
		XCTAssertEqual(onRow.voiceText, "GENERAL", "the widget on the row still gets the events")

		offRow = nil
		XCTAssertNil(offRow)
		XCTAssertTrue(transport.isOpen, "nor when it goes away")
		transport.receive(["cmd": "DISPATCH", "evt": "VOICE_CHANNEL_SELECT", "data": ["channel_id": NSNull()]])
		scheduler.advance(by: 200)
		XCTAssertNil(onRow.voiceText)

		// The last widget that wants it leaving the row stops it.
		onRow.view.removeFromSuperview()
		XCTAssertFalse(transport.isOpen)
	}

	/// Turning Reduce Motion on while a long name shows cuts it at once.
	func testReduceMotionAppliesLive() {
		voiceOn = true
		let long = "A VERY LONG VOICE CHANNEL NAME THAT DOES NOT FIT"
		let widget = makeWidget(labels: inCallLive)
		placeOnRow(widget)
		widget.voiceStatus.handle(.channel(id: "C1", name: long, members: [:]))
		scheduler.advance(by: 200)
		XCTAssertEqual(widget.voiceText, long)
		reduceMotion = true
		center.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
		XCTAssertTrue(widget.voiceText?.hasSuffix("...") == true)
		XCTAssertFalse(widget.voiceLabel.isScrolling)
		reduceMotion = false
		center.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
		XCTAssertEqual(widget.voiceText, long)
	}

	/// The session runs only while the switch is on, the row is active and the widget is on
	/// the row; its events reach the status.
	func testSessionRunsOnlyWhileSwitchOnAndRowActive() throws {
		let session = makeVoiceSession()
		let widget = makeWidget(labels: inCallLive, onRow: false)
		XCTAssertTrue(voiceTransports.isEmpty, "switch off: no socket")
		voiceOn = true
		center.post(name: .discordVoiceStatusDidChange, object: nil)
		XCTAssertTrue(voiceTransports.isEmpty, "not on an active row yet")
		placeOnRow(widget)
		XCTAssertEqual(voiceTransports.count, 1)
		let transport = try XCTUnwrap(voiceTransports.last)
		XCTAssertTrue(transport.isOpen)
		transport.ready()
		transport.reply(to: "AUTHENTICATE", data: ["user": ["id": "1"]])
		XCTAssertEqual(session.state, .connected)
		transport.reply(to: "GET_SELECTED_VOICE_CHANNEL", data: ["id": "C1", "name": "General", "voice_states": []])
		scheduler.advance(by: 200)
		XCTAssertEqual(widget.voiceText, "GENERAL")

		activity.update(rowVisible: false, locked: false, screensAsleep: false, touchBarAvailable: true)
		XCTAssertFalse(transport.isOpen)
		scheduler.advance(by: 200)
		XCTAssertNil(widget.voiceStatus.channel, "names are dropped when the session stops")

		activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: true)
		XCTAssertEqual(voiceTransports.count, 2)
		voiceOn = false
		center.post(name: .discordVoiceStatusDidChange, object: nil)
		XCTAssertFalse(try XCTUnwrap(voiceTransports.last).isOpen)
		XCTAssertEqual(voiceTransports.count, 2)
	}

}
