//
//  DiscordWidget.swift
//  Touchbar Customizations
//
//  Discord on the row: Discord's real icon (tap: open or bring to the
//  front) with its unread badge, then a mic and a headphones button that mute and
//  deafen Discord through its own Touch Bar buttons. 0 pt when Discord is not
//  installed, 28 pt out of a call, 84 pt in a call. Red only for the live mic; no
//  boxes. Nothing animates (the 150 ms touch feedback is a colour change), so Reduce
//  Motion changes nothing.
//
//  With "Show voice channel" on, in the full-width layout, a call also shows the voice
//  channel or who is speaking in a 100 pt text window after the headphones (190 pt in
//  all). That text comes from `DiscordRPCSession`, which runs only while the switch is
//  on and the widget is on the active row; the widget itself makes no request.
//

import AppKit
import Combine
import PockKit

/// A pixel glyph on a full-height hit area, no bezel.
final class DiscordGlyphButton: NSButton {

	let glyphView = NSImageView()
	private(set) var layers: [DiscordGlyphs.Layer] = []
	/// Called when a finger (or the mouse) goes down, before the button tracks it.
	var onTouchDown: (() -> Void)?

	/// The colours drawn, bottom layer first, each once.
	var colors: [PixelColor] {
		var seen: [PixelColor] = []
		for layer in layers where !seen.contains(layer.color) {
			seen.append(layer.color)
		}
		return seen
	}

	init(frame: NSRect, glyphFrame: NSRect) {
		super.init(frame: frame)
		title = ""
		image = nil
		isBordered = false
		bezelStyle = .regularSquare
		setButtonType(.momentaryChange)
		glyphView.imageScaling = .scaleNone
		glyphView.imageAlignment = .alignBottomLeft
		glyphView.imageFrameStyle = .none
		glyphView.isEditable = false
		glyphView.setAccessibilityElement(false)
		glyphView.frame = glyphFrame
		addSubview(glyphView)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override var isFlipped: Bool {
		return false
	}

	func setLayers(_ next: [DiscordGlyphs.Layer]) {
		guard next != layers || glyphView.image == nil else {
			return
		}
		layers = next
		glyphView.image = DiscordGlyphs.image(next)
	}

	/// The glyph never takes the click: the whole button does.
	override func hitTest(_ point: NSPoint) -> NSView? {
		guard isHidden == false, frame.contains(point) else {
			return nil
		}
		return self
	}

	/// Feedback on touch-down; `super` then tracks the touch and sends the action on lift,
	/// as before.
	override func mouseDown(with event: NSEvent) {
		onTouchDown?()
		super.mouseDown(with: event)
	}

}

/// Discord's icon with the badge on its top-right corner; the whole slot is the hit area.
final class DiscordIconButton: NSButton {

	let iconView = NSImageView()
	let badgeView = NSImageView()

	init() {
		super.init(frame: NSRect(x: 0, y: 0, width: DiscordWidget.iconSlot, height: DiscordWidget.height))
		title = ""
		image = nil
		isBordered = false
		bezelStyle = .regularSquare
		setButtonType(.momentaryChange)
		for view in [iconView, badgeView] {
			view.imageScaling = .scaleNone
			view.imageFrameStyle = .none
			view.isEditable = false
			view.setAccessibilityElement(false)
			addSubview(view)
		}
		// The icon fills the top 28 pt, as the Launcher's icons (R10: y 2-30 from the bottom).
		iconView.frame = NSRect(x: 0, y: LauncherButton.dotSide, width: DiscordWidget.iconSlot, height: DiscordWidget.iconSlot)
		badgeView.isHidden = true
		(cell as? PressReportingButtonCell)?.onPressChange = { [weak self] pressed in
			self?.iconView.alphaValue = pressed ? 0.6 : 1
		}
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override var isFlipped: Bool {
		return false
	}

	/// The icon dims while touched, as the Launcher's icons do; the badge stays.
	/// See `PressReportingButtonCell`.
	override class var cellClass: AnyClass? {
		get { PressReportingButtonCell.self }
		set { /* fixed: the dim needs the reporting cell */ }
	}

	override func hitTest(_ point: NSPoint) -> NSView? {
		guard isHidden == false, frame.contains(point) else {
			return nil
		}
		return self
	}

}

final class DiscordWidget: NSObject, PKWidget {

	static let identifier: String = BuiltInWidgets.discordIdentifier
	static let height: CGFloat = 30
	static let iconSlot: CGFloat = 28
	static let gap: CGFloat = 6
	static let cellWidth: CGFloat = 22
	/// Icon, gap, mic cell, gap, headphones cell.
	static let inCallWidth: CGFloat = 84
	/// Glyphs sit at y 8-22 pt from the top, as Now Playing's.
	static let glyphBottom: CGFloat = 8
	/// The mic's hit area takes 4 pt of the gap before it (x 30-56; glyph 36-54, centred in
	/// its 22 pt cell 34-56).
	static let micHitFrame = NSRect(x: 30, y: 0, width: 26, height: 30)
	static let soundHitFrame = NSRect(x: 62, y: 0, width: 22, height: 30)
	static let feedbackMs = 150
	/// In a call with voice status shown: 84 pt, a 6 pt gap, the 100 pt text window.
	static let voiceStatusWidth: CGFloat = 190
	static let voiceWindowFrame = NSRect(x: 90, y: 0, width: 100, height: 30)
	/// The speaking dot: 2×2 px at 2 pt per px, at the window's left, level with the caps.
	static let voiceDotFrame = NSRect(x: 0, y: 14, width: 4, height: 4)
	/// The text starts after the dot's column, so it does not move when the dot shows.
	static let voiceTextX: CGFloat = 8
	static let voiceTextWidth: CGFloat = 100 - 8
	static let voiceTextBottom: CGFloat = 9
	static let voiceTextHeight: CGFloat = 12

	var customizationLabel: String = "Discord"
	var view: NSView!

	let iconButton = DiscordIconButton()
	let micButton = DiscordGlyphButton(frame: DiscordWidget.micHitFrame,
									   glyphFrame: NSRect(x: 6, y: DiscordWidget.glyphBottom, width: 18, height: 14))
	let soundButton = DiscordGlyphButton(frame: DiscordWidget.soundHitFrame,
										 glyphFrame: NSRect(x: 4, y: DiscordWidget.glyphBottom, width: 14, height: 14))
	var badgeView: NSImageView { iconButton.badgeView }

	/// The voice status: dot and text inside the 100 pt window.
	let voiceView = NSView(frame: DiscordWidget.voiceWindowFrame)
	let voiceDot = NSView(frame: DiscordWidget.voiceDotFrame)
	let voiceLabel: PKScrollingLabel
	let voiceStatus: DiscordVoiceStatus
	/// The text drawn (upper case, truncated under Reduce Motion); nil while empty.
	private(set) var voiceText: String?
	/// The colours drawn in the window: the dot (while someone speaks), then the text.
	private(set) var voiceColors: [PixelColor] = []

	let row: DiscordFunctionRow
	let badge: DiscordUnreadBadge
	let reader: AXReading
	private let toggler: DiscordToggling
	private let launcher: DiscordLauncher
	private let activity: RowActivity
	private let scheduler: BuddyScheduling
	private let session: DiscordRPCSession
	private let voiceEnabled: () -> Bool
	private let layoutStyle: () -> LayoutStyle
	private let reduceMotion: () -> Bool
	private let notificationCenter: NotificationCenter
	private let accessibilityCenter: NotificationCenter
	private var settingsObservers: [NSObjectProtocol] = []
	private var sessionObserver: NSObjectProtocol?
	private var motionObserver: NSObjectProtocol?
	private var eventSubscription: AnyCancellable?

	private(set) var width: CGFloat = 0
	/// The badge's digits; nil for the dot and for no badge.
	private(set) var badgeText: String?
	private(set) var badgeLayers: [DiscordGlyphs.Layer] = []
	/// The badge's colours while it shows; empty while hidden.
	var badgeColors: [PixelColor] {
		return badgeView.isHidden ? [] : badgeLayers.map(\.color)
	}

	private var pressed: DiscordButtonKind?
	private var feedback: Cancellable?
	private var widthConstraint: NSLayoutConstraint!
	private var activityObserver: NSObjectProtocol?
	private var iconLoaded = false

	init(row: DiscordFunctionRow, toggler: DiscordToggling, badge: DiscordUnreadBadge, launcher: DiscordLauncher,
		 reader: AXReading, activity: RowActivity, scheduler: BuddyScheduling = TimerBuddyScheduler.makeDefault(),
		 session: DiscordRPCSession = DiscordRPCSession.shared,
		 voiceEnabled: @escaping () -> Bool = { Preferences[.discordVoiceStatusEnabled] },
		 layoutStyle: @escaping () -> LayoutStyle = { Preferences[.layoutStyle] },
		 reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
		 notificationCenter: NotificationCenter = .default,
		 accessibilityCenter: NotificationCenter = NSWorkspace.shared.notificationCenter) {
		self.row = row
		self.toggler = toggler
		self.badge = badge
		self.launcher = launcher
		self.reader = reader
		self.activity = activity
		self.scheduler = scheduler
		self.session = session
		self.voiceEnabled = voiceEnabled
		self.layoutStyle = layoutStyle
		self.reduceMotion = reduceMotion
		self.notificationCenter = notificationCenter
		self.accessibilityCenter = accessibilityCenter
		self.voiceLabel = PKScrollingLabel(reduceMotion: reduceMotion)
		self.voiceStatus = DiscordVoiceStatus(scheduler: scheduler)
		super.init()
		buildView()
		voiceStatus.onChange = { [weak self] in
			self?.refreshVoice()
		}
		// Every widget listens; none replaces another's listener.
		eventSubscription = session.observeEvents { [weak self] event in
			self?.voiceStatus.handle(event)
		}
		sessionObserver = notificationCenter.addObserver(forName: .discordVoiceSessionDidChange, object: session,
														 queue: nil) { [weak self] _ in
			guard let self, self.session.state != .connected else {
				return
			}
			// Names belong to the connection that sent them.
			self.voiceStatus.clear()
		}
		for name in [NSNotification.Name.discordVoiceStatusDidChange, .shouldReloadRow] {
			settingsObservers.append(notificationCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
				self?.refresh()
				self?.updateSession()
			})
		}
		// Reduce Motion can change while the text shows: cut or restore it at once.
		motionObserver = accessibilityCenter.addObserver(
			forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
			self?.refreshVoice()
		}
		// Discord installed or removed while the app runs: its launch and quit are the cheap hint.
		row.onProcessesChanged = { [weak self] in
			self?.placementChanged()
		}
		row.onChange = { [weak self] _ in
			self?.refresh()
			// Discord may just have started or quit.
			self?.updateSession()
		}
		badge.onChange = { [weak self] _ in
			self?.refresh()
		}
		activityObserver = activity.notificationCenter.addObserver(forName: .rowActivityDidChange, object: activity,
																	queue: nil) { [weak self] _ in
			self?.refresh()
			self?.updateSession()
		}
		refresh()
	}

	/// The live types; under XCTest every one is inert (no Accessibility, no Dock, no
	/// Discord, no timers).
	required convenience override init() {
		let activity = RowActivity.shared
		let scheduler = TimerBuddyScheduler.makeDefault()
		let reader = LiveAXReader.makeDefault()
		let processes = WorkspaceDiscordProcesses.makeDefault()
		let row = DiscordFunctionRow(reader: reader, workspace: processes, activity: activity, scheduler: scheduler)
		let toggler = DiscordToggler(row: row, reader: reader, method: .axPress,
									 clock: { ProcessInfo.processInfo.systemUptime })
		let badge = DiscordUnreadBadge(reader: LiveDockBadgeReader.makeDefault(), activity: activity,
									   scheduler: scheduler, workspace: processes)
		self.init(row: row, toggler: toggler, badge: badge, launcher: DiscordLauncher.shared,
				  reader: reader, activity: activity, scheduler: scheduler)
	}

	deinit {
		feedback?.cancel()
		if let activityObserver {
			activity.notificationCenter.removeObserver(activityObserver)
		}
		settingsObservers.forEach(notificationCenter.removeObserver)
		if let sessionObserver {
			notificationCenter.removeObserver(sessionObserver)
		}
		if let motionObserver {
			accessibilityCenter.removeObserver(motionObserver)
		}
		// Lets go only of this widget's own want: one that never wanted the session
		// changes nothing.
		session.setWants(false, owner: self)
	}

	// MARK: View

	private func buildView() {
		let container = WindowReportingView(frame: NSRect(x: 0, y: 0, width: 0, height: DiscordWidget.height))
		container.windowDidChange = { [weak self] in
			self?.placementChanged()
		}
		container.translatesAutoresizingMaskIntoConstraints = false
		widthConstraint = container.widthAnchor.constraint(equalToConstant: 0)
		NSLayoutConstraint.activate([
			widthConstraint,
			container.heightAnchor.constraint(equalToConstant: DiscordWidget.height)
		])
		iconButton.target = self
		iconButton.action = #selector(iconPressed)
		micButton.target = self
		micButton.action = #selector(micPressed)
		micButton.onTouchDown = { [weak self] in
			self?.showFeedback(.mute)
		}
		soundButton.target = self
		soundButton.action = #selector(soundPressed)
		soundButton.onTouchDown = { [weak self] in
			self?.showFeedback(.deafen)
		}
		for button in [iconButton, micButton, soundButton] as [NSButton] {
			container.addSubview(button)
		}
		voiceDot.wantsLayer = true
		voiceDot.layer?.backgroundColor = Palette.red.nsColor.cgColor
		voiceDot.isHidden = true
		voiceLabel.frame = NSRect(x: DiscordWidget.voiceTextX, y: DiscordWidget.voiceTextBottom, width: 0,
								  height: DiscordWidget.voiceTextHeight)
		voiceView.addSubview(voiceDot)
		voiceView.addSubview(voiceLabel)
		voiceView.isHidden = true
		voiceView.setAccessibilityElement(true)
		voiceView.setAccessibilityRole(.staticText)
		voiceView.setAccessibilityLabel("Discord voice channel")
		container.addSubview(voiceView)
		iconButton.setAccessibilityLabel("Open Discord")
		micButton.setAccessibilityLabel("Discord microphone")
		soundButton.setAccessibilityLabel("Discord sound")
		container.setAccessibilityElement(true)
		container.setAccessibilityRole(.group)
		container.setAccessibilityLabel(customizationLabel)
		view = container
	}

	/// The badge polls only while the widget is on the row and Discord is installed.
	private func placementChanged() {
		let onRow = view?.window != nil && launcher.isInstalled
		badge.isOnRow = onRow
		row.isOnRow = onRow
		refresh()
		updateSession()
	}

	private func loadIconIfNeeded() {
		guard !iconLoaded, let url = launcher.applicationURL else {
			return
		}
		iconLoaded = true
		let icon = launcher.locator.icon(forFile: url.path)
		iconButton.iconView.image = LauncherIcon.cropped(icon, side: DiscordWidget.iconSlot)
	}

	/// Draws the state Discord reports; nothing here guesses ahead of a re-read.
	private func refresh() {
		let installed = launcher.isInstalled
		let trusted = installed && reader.isTrusted()
		let state = row.state
		let showButtons = trusted && state.inCall

		let showVoice = showButtons && voiceStatusAllowed
		let inCallWidth = showVoice ? DiscordWidget.voiceStatusWidth : DiscordWidget.inCallWidth
		let nextWidth: CGFloat = !installed ? 0 : (showButtons ? inCallWidth : DiscordWidget.iconSlot)
		if nextWidth != width || widthConstraint.constant != nextWidth {
			width = nextWidth
			widthConstraint.constant = nextWidth
			view.setFrameSize(NSSize(width: nextWidth, height: DiscordWidget.height))
		}
		if installed {
			loadIconIfNeeded()
		}
		iconButton.isHidden = !installed
		micButton.isHidden = !showButtons
		soundButton.isHidden = !showButtons
		if voiceView.isHidden == showVoice {
			voiceView.isHidden = !showVoice
			refreshVoice()
		}

		let mic = micLayers(state.mic)
		let sound = soundLayers(state.sound)
		micButton.setLayers(pressed == .mute ? flashed(mic) : mic)
		soundButton.setLayers(pressed == .deafen ? flashed(sound) : sound)
		// Dim glyphs are inert: disabled for touch and VoiceOver (the glyph view draws, so
		// no pixel changes).
		micButton.isEnabled = state.mic != .unknown
		soundButton.isEnabled = state.sound != .unknown
		micButton.setAccessibilityValue(micValue(state.mic))
		soundButton.setAccessibilityValue(soundValue(state.sound))

		refreshBadge(visible: trusted)
	}

	// MARK: Voice status

	/// The switch is on and the row is full width (next to the Control Strip there is no room).
	private var voiceStatusAllowed: Bool {
		return voiceEnabled() && layoutStyle() == .fullWidth
	}

	/// This widget wants the session while its status can show: switch on, full width,
	/// Discord installed, the widget on the active row. The session runs while any widget
	/// wants it; this one drops its names when it stops wanting.
	private func updateSession() {
		let wants = voiceStatusAllowed && launcher.isInstalled && view?.window != nil && activity.isActive
		session.setWants(wants, owner: self)
		if !wants {
			voiceStatus.clear()
		}
		refreshScrolling()
	}

	/// Draws the channel (lavender) or the speaker (near-white, with the red dot while they
	/// speak). Under Reduce Motion long text is cut to fit instead of scrolling.
	private func refreshVoice() {
		voiceView.setAccessibilityValue(voiceStatus.accessibilityValue)
		let speaking = voiceStatus.isSpeaking
		let shown: (text: String, color: PixelColor)?
		if let speaker = voiceStatus.speaker {
			shown = (speaker, Palette.nearWhite)
		} else if let channel = voiceStatus.channel {
			shown = (channel, Palette.lavender)
		} else {
			shown = nil
		}
		voiceDot.isHidden = !(speaking && shown != nil)
		guard let shown, !voiceView.isHidden else {
			voiceText = nil
			voiceColors = []
			voiceLabel.textImage = nil
			voiceLabel.setFrameSize(NSSize(width: 0, height: DiscordWidget.voiceTextHeight))
			return
		}
		var text = NowPlayingWidget.displayText(shown.text)
		if reduceMotion() {
			text = DiscordWidget.truncated(text, toFit: DiscordWidget.voiceTextWidth)
		}
		if text != voiceText || shown.color != voiceColors.last {
			voiceLabel.textImage = PixelText.image(text, font: .regular, pointsPerPixel: 2, color: shown.color,
												   descenderRows: PixelText.descenderRows)
		}
		voiceText = text
		voiceColors = (voiceDot.isHidden ? [] : [Palette.red]) + [shown.color]
		// As wide as the text, so short text sits at the left of the window.
		let width = min(ceil(voiceLabel.stringSize.width), DiscordWidget.voiceTextWidth)
		voiceLabel.setFrameSize(NSSize(width: width, height: DiscordWidget.voiceTextHeight))
		refreshScrolling()
	}

	/// The text scrolls only while it shows on the active row.
	private func refreshScrolling() {
		if !voiceView.isHidden && voiceText != nil && activity.isActive && view?.window != nil {
			voiceLabel.resume()
		} else {
			voiceLabel.pause()
		}
	}

	/// `text`, cut at the end with "..." so it fits `width` points; unchanged when it fits.
	static func truncated(_ text: String, toFit width: CGFloat) -> String {
		func fits(_ candidate: String) -> Bool {
			CGFloat(PixelText.width(candidate, font: .regular, pointsPerPixel: 2)) <= width
		}
		guard !fits(text) else {
			return text
		}
		var kept = text
		while !kept.isEmpty {
			kept.removeLast()
			let candidate = kept.trimmingCharacters(in: .whitespaces) + "..."
			if fits(candidate) {
				return candidate
			}
		}
		return "..."
	}

	private func micLayers(_ mic: DiscordVoiceState.Mic) -> [DiscordGlyphs.Layer] {
		switch mic {
		case .live: return DiscordGlyphs.mic(Palette.red)
		case .muted: return DiscordGlyphs.mutedMic
		case .unknown: return DiscordGlyphs.mic(Palette.hood)
		}
	}

	private func soundLayers(_ sound: DiscordVoiceState.Sound) -> [DiscordGlyphs.Layer] {
		switch sound {
		case .on: return DiscordGlyphs.headphones(Palette.lavender)
		case .deafened: return DiscordGlyphs.deafenedHeadphones
		case .unknown: return DiscordGlyphs.headphones(Palette.hood)
		}
	}

	/// The touch flash: the glyph near-white, its slash (if any) in `hood` so it stays readable.
	private func flashed(_ layers: [DiscordGlyphs.Layer]) -> [DiscordGlyphs.Layer] {
		return layers.enumerated().map { index, layer in
			DiscordGlyphs.Layer(rows: layer.rows, color: index == 0 ? Palette.nearWhite : Palette.hood)
		}
	}

	private func micValue(_ mic: DiscordVoiceState.Mic) -> String {
		switch mic {
		case .live: return "on"
		case .muted: return "muted"
		case .unknown: return "unknown"
		}
	}

	private func soundValue(_ sound: DiscordVoiceState.Sound) -> String {
		switch sound {
		case .on: return "on"
		case .deafened: return "deafened"
		case .unknown: return "unknown"
		}
	}

	private func refreshBadge(visible: Bool) {
		let current = visible ? badge.badge : .none
		let value: String?
		switch current {
		case .none:
			value = nil
		case .unread:
			value = "unread messages"
		case .mentions(let count):
			value = count == 1 ? "1 mention" : "\(count) mentions"
		}
		iconButton.setAccessibilityValue(value)
		guard current != .none else {
			badgeView.isHidden = true
			badgeText = nil
			return
		}
		let text = current.text
		let layers = DiscordGlyphs.badge(text: text)
		if layers != badgeLayers || badgeView.image == nil {
			badgeLayers = layers
			badgeView.image = DiscordGlyphs.image(layers)
			let size = DiscordGlyphs.size(of: layers)
			// Top-right corner of the icon, flush with its top.
			badgeView.frame = NSRect(x: DiscordWidget.iconSlot - size.width, y: DiscordWidget.height - size.height,
									 width: size.width, height: size.height)
		}
		badgeText = text
		badgeView.isHidden = false
	}

	// MARK: Taps

	@objc private func iconPressed() {
		iconTapped()
	}

	@objc private func micPressed() {
		micTapped()
	}

	@objc private func soundPressed() {
		soundTapped()
	}

	/// Opens Discord, or brings it to the front.
	func iconTapped() {
		launcher.open()
	}

	/// Asks Discord to mute or unmute; the glyph follows only when Discord confirms.
	func micTapped() {
		showFeedback(.mute)
		toggler.toggle(.mute)
	}

	/// Asks Discord to deafen or undeafen; the glyph follows only when Discord confirms.
	func soundTapped() {
		showFeedback(.deafen)
		toggler.toggle(.deafen)
	}

	/// The touched glyph turns near-white for 150 ms: a colour change, not motion. Not
	/// for a dim (unknown) glyph, which is inert.
	private func showFeedback(_ kind: DiscordButtonKind) {
		let state = row.state
		let known = kind == .mute ? state.mic != .unknown : state.sound != .unknown
		guard state.inCall, known else {
			return
		}
		feedback?.cancel()
		pressed = kind
		refresh()
		feedback = scheduler.after(DiscordWidget.feedbackMs) { [weak self] in
			self?.pressed = nil
			self?.feedback = nil
			self?.refresh()
		}
	}

}
