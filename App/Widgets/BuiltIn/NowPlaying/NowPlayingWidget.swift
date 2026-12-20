//
//  NowPlayingWidget.swift
//  Touchbar Customizations
//
//  Spotify's track on the Touch Bar: title over artist in Silkscreen, a thin
//  progress line under them, a muted-speaker glyph while the output is muted, and
//  previous / play-pause / next glyph buttons. Zero width while nothing plays;
//  ALLOW while Spotify may not be controlled. Nothing runs while the row is inactive.
//  With the cover switch (Manage widgets… › Now Playing) on, a 30 pt pixelated album cover sits first ("?"
//  until it is ready); it is fetched only when the track changes.
//

import AppKit
import Combine
import PockKit

extension NSNotification.Name {
	/// The "Show Spotify album covers" switch (Manage widgets… › Now Playing) changed.
	static let spotifyCoversDidChange = NSNotification.Name("spotifyCoversDidChange")
}

/// Where the widget gets album covers. `SpotifyArtworkFetcher` in the app. Main thread.
protocol CoverFetching: AnyObject {
	/// The cover already in memory; never fetches.
	func cachedCover(for track: NowPlayingTrack) -> CGImage?
	func artwork(for track: NowPlayingTrack, completion: @escaping (CGImage?) -> Void)
	func clearCache()
}

/// A pixel glyph on a full-height hit area, no bezel. The glyph sits where the
/// widget places it; the pressed glyph swaps colour.
final class NowPlayingGlyphButton: NSButton {

	let glyphView = NSImageView()
	private let color: PixelColor
	private let pressedColor: PixelColor
	private(set) var glyph: [String] = []

	init(glyph: [String], color: PixelColor, pressedColor: PixelColor, label: String) {
		self.color = color
		self.pressedColor = pressedColor
		super.init(frame: NSRect(x: 0, y: 0, width: NowPlayingGlyphs.side, height: NowPlayingWidget.height))
		title = ""
		image = nil
		isBordered = false
		bezelStyle = .regularSquare
		setButtonType(.momentaryChange)
		setAccessibilityLabel(label)
		glyphView.imageScaling = .scaleNone
		glyphView.imageFrameStyle = .none
		glyphView.isEditable = false
		glyphView.setAccessibilityElement(false)
		addSubview(glyphView)
		setGlyph(glyph)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override var isFlipped: Bool {
		return false
	}

	/// Puts the 14 pt glyph at `x` (button coordinates), on the glyph row y = 8 pt.
	func placeGlyph(at x: CGFloat) {
		glyphView.frame = NSRect(x: x, y: NowPlayingWidget.glyphBottom, width: NowPlayingGlyphs.side, height: NowPlayingGlyphs.side)
	}

	func setGlyph(_ rows: [String]) {
		guard rows != glyph else {
			return
		}
		glyph = rows
		showGlyph()
	}

	override var isHighlighted: Bool {
		didSet { if isHighlighted != oldValue { showGlyph() } }
	}

	private func showGlyph() {
		glyphView.image = NowPlayingGlyphs.image(glyph, color: isHighlighted ? pressedColor : color)
	}

	/// The glyph never takes the click: the whole button does.
	override func hitTest(_ point: NSPoint) -> NSView? {
		guard isHidden == false, frame.contains(point) else {
			return nil
		}
		return self
	}

}

/// The 1 pt line under the text: a dim track and the elapsed part, snapped to 2 pt.
/// Redraws only when the drawn fill or its colour changes.
final class NowPlayingProgressView: NSView {

	/// Times a redraw was asked for (visible to tests).
	private(set) var invalidations = 0

	var fraction: Double = 0 {
		didSet {
			let width = bounds.width
			if NowPlayingWidget.fillWidth(fraction: fraction, window: width) != NowPlayingWidget.fillWidth(fraction: oldValue, window: width) {
				invalidate()
			}
		}
	}
	/// Red while playing; dim violet otherwise.
	var isLive = false {
		didSet { if isLive != oldValue { invalidate() } }
	}

	private func invalidate() {
		invalidations += 1
		needsDisplay = true
	}

	override func draw(_ dirtyRect: NSRect) {
		guard let context = NSGraphicsContext.current?.cgContext else {
			return
		}
		context.setShouldAntialias(false)
		context.setFillColor(Palette.hoodShade.cgColor)
		context.fill(bounds)
		let fill = NowPlayingWidget.fillWidth(fraction: fraction, window: bounds.width)
		guard fill > 0 else {
			return
		}
		context.setFillColor((isLive ? Palette.red : Palette.faceShade).cgColor)
		context.fill(NSRect(x: 0, y: 0, width: fill, height: bounds.height))
	}

}

/// The widget's own view; reports when it enters or leaves a window.
final class NowPlayingContainerView: NSView {

	var windowDidChange: (() -> Void)?

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		windowDidChange?()
	}

}

final class NowPlayingWidget: NSObject, PKWidget {

	static let identifier: String = BuiltInWidgets.nowPlayingIdentifier
	static let height: CGFloat = 30
	/// The text window in the full-width layout, where there is room.
	static let wideTextWindow: CGFloat = 260
	/// Full width while Discord's voice status is on, so the row still fits.
	static let voiceStatusTextWindow: CGFloat = 152
	/// Next to the Control Strip (Gary: room for his Launcher apps).
	static let stripTextWindow: CGFloat = 116
	/// Next to the Control Strip with 8 or more Launcher apps, so the buddy is never shed.
	static let narrowTextWindow: CGFloat = 100
	/// The cover: 15 x 15 pixels at 2 pt, then a 6 pt gap before the text.
	static let coverSide: CGFloat = 30
	static let coverGap: CGFloat = 6
	static let controlsGap: CGFloat = 8
	/// Three 14 pt glyphs, 10 pt apart.
	static let controlsWidth: CGFloat = 62
	static let glyphPitch: CGFloat = 24
	/// The muted glyph and its gap, carved from the end of the text window.
	static let muteWidth: CGFloat = 24
	static let allowWidth: CGFloat = 58
	/// Bottom edge of the glyphs: rows y = 8...22 pt from the top.
	static let glyphBottom: CGFloat = 8
	/// Bottom edges of the 12 pt label views (5 cap rows and 1 descender row at 2 pt), so
	/// the cap tops land at y = 2 and y = 15 pt and each descender leaves a 1 pt gap.
	static let titleBottom: CGFloat = 16
	static let artistBottom: CGFloat = 3
	static let labelHeight: CGFloat = 12
	/// The progress line: y = 28 pt from the top, 1 pt tall.
	static let progressBottom: CGFloat = 1
	static let progressHeight: CGFloat = 1
	static let progressIntervalMs = 1000
	/// Longer titles are cut before rendering; nobody reads past this, even on the 260 pt window.
	static let maxCharacters = 200

	static let automationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")

	/// Full width: 260 pt, or 152 pt while Discord's voice status is on. Next to the Control
	/// Strip: 116 pt, or 100 pt with 8 or more Launcher apps (covers on or off; the cover's
	/// own 36 pt is added by `width`).
	static func textWindow(layout: LayoutStyle, launcherApps: Int, coversOn: Bool,
						   voiceStatusOn: Bool = false) -> CGFloat {
		switch layout {
		case .fullWidth:
			return voiceStatusOn ? voiceStatusTextWindow : wideTextWindow
		case .withControlStrip:
			return launcherApps >= 8 ? narrowTextWindow : stripTextWindow
		}
	}

	/// Covers off.
	static func width(textWindow: CGFloat) -> CGFloat {
		return textWindow + controlsGap + controlsWidth
	}

	/// With covers on, the 30 pt cover and its 6 pt gap come first.
	static func width(textWindow: CGFloat, coversOn: Bool) -> CGFloat {
		return (coversOn ? coverSide + coverGap : 0) + width(textWindow: textWindow)
	}

	/// Position over duration, 0...1; 0 when the duration is 0 or anything is not finite.
	static func progressFraction(position: TimeInterval, duration: TimeInterval) -> Double {
		guard position.isFinite, duration.isFinite, duration > 0 else {
			return 0
		}
		return min(1, max(0, position / duration))
	}

	/// The filled length, snapped to whole font pixels (2 pt).
	static func fillWidth(fraction: Double, window: CGFloat) -> CGFloat {
		let raw = window * CGFloat(min(1, max(0, fraction.isFinite ? fraction : 0)))
		return min(window, (raw / 2).rounded() * 2)
	}

	private static let glyphFont: CTFont? = PixelFont.regular.cgFont.map { CTFontCreateWithGraphicsFont($0, 8, nil, nil) }

	/// Upper-cased, with every character Silkscreen can't draw replaced by `?`.
	static func displayText(_ text: String) -> String {
		let upper = String(text.prefix(maxCharacters)).uppercased()
		guard let font = glyphFont else {
			return upper
		}
		var out = ""
		for character in upper {
			let units = Array(String(character).utf16)
			var glyphs = [CGGlyph](repeating: 0, count: units.count)
			let found = CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count)
			out.append(found && !glyphs.contains(0) ? character : "?")
		}
		return out
	}

	var customizationLabel: String = "Now Playing"
	var view: NSView!

	let titleLabel: PKScrollingLabel
	let artistLabel: PKScrollingLabel
	let progressView = NowPlayingProgressView()
	let muteView = NSImageView()
	let previousButton = NowPlayingGlyphButton(glyph: NowPlayingGlyphs.previous, color: Palette.lavender,
											   pressedColor: Palette.nearWhite, label: "Previous")
	let playPauseButton = NowPlayingGlyphButton(glyph: NowPlayingGlyphs.play, color: Palette.nearWhite,
												pressedColor: Palette.lavender, label: "Play or pause")
	let nextButton = NowPlayingGlyphButton(glyph: NowPlayingGlyphs.next, color: Palette.lavender,
										   pressedColor: Palette.nearWhite, label: "Next")
	let allowButton = NSButton()
	let coverView = PixelImageView()

	/// Every view inside the widget.
	var contentViews: [NSView] {
		return [coverView, titleLabel, artistLabel, progressView, muteView, previousButton, playPauseButton, nextButton, allowButton]
	}
	var playPauseGlyph: [String] { playPauseButton.glyph }
	/// The text window less the muted glyph while it shows.
	var visibleTextWindow: CGFloat { isMuted ? textWindow - NowPlayingWidget.muteWidth : textWindow }
	private(set) var shownTitle: String?
	private(set) var shownArtist: String?
	/// Times the progress line was recomputed (visible to tests).
	private(set) var progressUpdates = 0
	/// True between subscribing to the sources and cancelling.
	private(set) var isRunning = false

	private let source: NowPlayingSourcing
	private let muteSource: OutputMuting
	private let activity: RowActivity
	private let scheduler: BuddyScheduling
	private let reduceMotion: () -> Bool
	private let now: () -> Date
	private let openURL: (URL) -> Void
	private let workspaceCenter: NotificationCenter
	private let notificationCenter: NotificationCenter
	private let coverFetcher: CoverFetching
	private let coversEnabled: () -> Bool
	private let launcherAppCount: () -> Int
	private let layoutStyle: () -> LayoutStyle
	private let voiceStatusEnabled: () -> Bool
	private var textWindow: CGFloat
	private var coversOn: Bool
	/// Where the text window starts: after the cover while covers are on.
	private var textOrigin: CGFloat { coversOn ? NowPlayingWidget.coverSide + NowPlayingWidget.coverGap : 0 }
	private var state: NowPlayingState = .unavailable
	private var isMuted = false
	private var widthConstraint: NSLayoutConstraint!
	private var sourceSubscription: AnyCancellable?
	private var muteSubscription: AnyCancellable?
	private var progressTimer: Cancellable?
	private var activityObserver: NSObjectProtocol?
	private var workspaceObserver: NSObjectProtocol?
	private var settingsObservers: [NSObjectProtocol] = []
	private var trackChangeObserver: NSObjectProtocol?
	/// What the text images were last rendered from.
	private var renderedText: (title: String, artist: String, playing: Bool)?

	init(source: NowPlayingSourcing,
		 muteSource: OutputMuting,
		 activity: RowActivity,
		 scheduler: BuddyScheduling,
		 reduceMotion: @escaping () -> Bool,
		 now: @escaping () -> Date = { Date() },
		 openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
		 workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
		 notificationCenter: NotificationCenter = .default,
		 coverFetcher: CoverFetching = SpotifyArtworkFetcher.shared,
		 coversEnabled: @escaping () -> Bool = { Preferences[.spotifyCoversEnabled] },
		 launcherAppCount: @escaping () -> Int = { LauncherStore().apps().filter { $0.url != nil }.count },
		 layoutStyle: @escaping () -> LayoutStyle = { Preferences[.layoutStyle] },
		 voiceStatusEnabled: @escaping () -> Bool = { Preferences[.discordVoiceStatusEnabled] }) {
		self.source = source
		self.muteSource = muteSource
		self.activity = activity
		self.scheduler = scheduler
		self.reduceMotion = reduceMotion
		self.now = now
		self.openURL = openURL
		self.workspaceCenter = workspaceCenter
		self.notificationCenter = notificationCenter
		self.coverFetcher = coverFetcher
		self.coversEnabled = coversEnabled
		self.launcherAppCount = launcherAppCount
		self.layoutStyle = layoutStyle
		self.voiceStatusEnabled = voiceStatusEnabled
		let coversOn = coversEnabled()
		self.coversOn = coversOn
		self.textWindow = NowPlayingWidget.textWindow(layout: layoutStyle(), launcherApps: launcherAppCount(), coversOn: coversOn,
													  voiceStatusOn: voiceStatusEnabled())
		self.titleLabel = PKScrollingLabel(reduceMotion: reduceMotion)
		self.artistLabel = PKScrollingLabel(reduceMotion: reduceMotion)
		super.init()
		buildView()
		// Shows what the source already knows; nothing is subscribed or started here.
		show(source.state)
		observe()
	}

	/// Nothing starts here: the loader creates every widget in the test host too, and
	/// Customize creates widgets that never reach the row.
	required convenience override init() {
		self.init(source: SpotifyNowPlayingSource.shared,
				  muteSource: OutputVolumeSource.default,
				  activity: .shared,
				  scheduler: TimerBuddyScheduler.makeDefault(),
				  reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion })
	}

	deinit {
		sourceSubscription?.cancel()
		muteSubscription?.cancel()
		progressTimer?.cancel()
		titleLabel.pause()
		artistLabel.pause()
		if let activityObserver {
			activity.notificationCenter.removeObserver(activityObserver)
		}
		if let workspaceObserver {
			workspaceCenter.removeObserver(workspaceObserver)
		}
		settingsObservers.forEach { notificationCenter.removeObserver($0) }
		if let trackChangeObserver {
			notificationCenter.removeObserver(trackChangeObserver)
		}
	}

	// MARK: View

	private func buildView() {
		let container = NowPlayingContainerView(frame: NSRect(x: 0, y: 0, width: 0, height: NowPlayingWidget.height))
		container.windowDidChange = { [weak self] in
			self?.updateRunning()
		}
		container.translatesAutoresizingMaskIntoConstraints = false
		widthConstraint = container.widthAnchor.constraint(equalToConstant: 0)
		NSLayoutConstraint.activate([
			widthConstraint,
			container.heightAnchor.constraint(equalToConstant: NowPlayingWidget.height)
		])
		for label in [titleLabel, artistLabel] {
			label.speed = 20
			// Scrolls only while the row is active.
			label.pause()
			label.setAccessibilityElement(false)
		}
		muteView.imageScaling = .scaleNone
		muteView.imageFrameStyle = .none
		muteView.isEditable = false
		muteView.image = NowPlayingGlyphs.image(NowPlayingGlyphs.mute, color: Palette.faceShade)
		muteView.setAccessibilityLabel("Output muted")

		coverView.pointsPerPixel = 2
		coverView.frame = NSRect(x: 0, y: 0, width: NowPlayingWidget.coverSide, height: NowPlayingWidget.coverSide)
		coverView.setAccessibilityElement(true)
		coverView.setAccessibilityRole(.image)
		coverView.setAccessibilityLabel("Album cover")
		layoutControls()
		for button in [previousButton, playPauseButton, nextButton] {
			button.target = self
		}
		previousButton.action = #selector(previous)
		playPauseButton.action = #selector(playPause)
		nextButton.action = #selector(next)

		allowButton.title = ""
		allowButton.isBordered = false
		allowButton.bezelStyle = .regularSquare
		allowButton.setButtonType(.momentaryChange)
		allowButton.imagePosition = .imageOnly
		allowButton.imageScaling = .scaleNone
		allowButton.image = PixelText.image("ALLOW", font: .regular, pointsPerPixel: 2, color: Palette.lavender)
		allowButton.alternateImage = PixelText.image("ALLOW", font: .regular, pointsPerPixel: 2, color: Palette.nearWhite)
		allowButton.frame = NSRect(x: 0, y: 0, width: NowPlayingWidget.allowWidth, height: NowPlayingWidget.height)
		allowButton.setAccessibilityLabel("Allow control of Spotify")
		allowButton.target = self
		allowButton.action = #selector(allow)

		contentViews.forEach { container.addSubview($0) }
		container.setAccessibilityElement(true)
		container.setAccessibilityRole(.group)
		container.setAccessibilityLabel(customizationLabel)
		view = container
	}

	/// The hit areas tile the controls, from the end of the text window to the edge,
	/// split halfway between the glyphs; each glyph stays where the mock puts it.
	private func layoutControls() {
		let end = textOrigin + textWindow
		let glyphs = (0..<3).map { end + NowPlayingWidget.controlsGap + CGFloat($0) * NowPlayingWidget.glyphPitch }
		let edges = [end,
					 glyphs[1] - (NowPlayingWidget.glyphPitch - NowPlayingGlyphs.side) / 2,
					 glyphs[2] - (NowPlayingWidget.glyphPitch - NowPlayingGlyphs.side) / 2,
					 NowPlayingWidget.width(textWindow: textWindow, coversOn: coversOn)]
		for (index, button) in [previousButton, playPauseButton, nextButton].enumerated() {
			button.frame = NSRect(x: edges[index], y: 0, width: edges[index + 1] - edges[index], height: NowPlayingWidget.height)
			button.placeGlyph(at: glyphs[index] - edges[index])
		}
	}

	/// The cover switch, the Launcher list or the layout changed: new text window, cover
	/// on or off.
	private func settingsDidChange() {
		coversOn = coversEnabled()
		textWindow = NowPlayingWidget.textWindow(layout: layoutStyle(), launcherApps: launcherAppCount(), coversOn: coversOn,
												 voiceStatusOn: voiceStatusEnabled())
		layoutControls()
		show(state)
	}

	// MARK: State

	private func show(_ newState: NowPlayingState) {
		state = newState
		switch newState {
		case .playing(let track), .paused(let track):
			showTrack(track, playing: newState.isPlaying)
		case .notPermitted:
			clearText()
			hideCover()
			widthConstraint.constant = NowPlayingWidget.allowWidth
			contentViews.forEach { $0.isHidden = $0 !== allowButton }
			view.setAccessibilityValue("Not allowed to control Spotify")
		case .unavailable, .stopped:
			// Nothing playing: no idle display, zero width.
			clearText()
			hideCover()
			widthConstraint.constant = 0
			contentViews.forEach { $0.isHidden = true }
			view.setAccessibilityValue(nil)
		}
		armProgress()
	}

	/// Hidden labels keep no image and no scroll timer.
	private func clearText() {
		titleLabel.pause()
		artistLabel.pause()
		titleLabel.textImage = nil
		artistLabel.textImage = nil
		renderedText = nil
		shownTitle = nil
		shownArtist = nil
	}

	private func hideCover() {
		coverView.isHidden = true
		coverView.image = nil
	}

	/// The cached cover, or the "?" placeholder; never fetches. Hidden while covers are off.
	private func showCover(for track: NowPlayingTrack) {
		guard coversOn else {
			hideCover()
			return
		}
		coverView.isHidden = false
		let cover = coverFetcher.cachedCover(for: track) ?? CoverPixelator.placeholder
		if coverView.image !== cover {
			coverView.image = cover
		}
	}

	/// The one fetch trigger: a track change, while running with covers on.
	private func trackDidChange(_ track: NowPlayingTrack) {
		guard isRunning, coversOn else {
			return
		}
		coverFetcher.artwork(for: track) { [weak self] cover in
			self?.onMain { widget in
				// Shown only if that track still plays and covers are still on.
				guard let cover, widget.coversOn, let current = widget.state.track,
					  TrackChangeDetector.identity(of: current) == TrackChangeDetector.identity(of: track) else {
					return
				}
				widget.coverView.image = cover
			}
		}
	}

	private func showTrack(_ track: NowPlayingTrack, playing: Bool) {
		widthConstraint.constant = NowPlayingWidget.width(textWindow: textWindow, coversOn: coversOn)
		showCover(for: track)
		allowButton.isHidden = true
		[titleLabel, artistLabel, progressView, previousButton, playPauseButton, nextButton].forEach { $0.isHidden = false }
		let title = NowPlayingWidget.displayText(track.title)
		let artist = NowPlayingWidget.displayText(track.artist)
		if renderedText?.title != title || renderedText?.artist != artist || renderedText?.playing != playing {
			renderedText = (title, artist, playing)
			titleLabel.textImage = PixelText.image(title, font: .regular, pointsPerPixel: 2,
												   color: playing ? Palette.nearWhite : Palette.faceShade,
												   descenderRows: PixelText.descenderRows)
			artistLabel.textImage = PixelText.image(artist, font: .regular, pointsPerPixel: 2,
													color: playing ? Palette.lavender : Palette.faceShade,
													descenderRows: PixelText.descenderRows)
		}
		shownTitle = title
		shownArtist = artist
		playPauseButton.setGlyph(playing ? NowPlayingGlyphs.pause : NowPlayingGlyphs.play)
		view.setAccessibilityValue("\(track.title), \(track.artist)")
		layoutText()
		updateProgress()
		// Scrolls only while running (the row is active and shows the widget).
		if isRunning {
			titleLabel.resume()
			artistLabel.resume()
		}
	}

	/// Places the labels, the line and the muted glyph in the visible window.
	private func layoutText() {
		let window = visibleTextWindow
		let origin = textOrigin
		muteView.isHidden = !(isMuted && state.track != nil)
		muteView.frame = NSRect(x: origin + window + NowPlayingWidget.controlsGap, y: NowPlayingWidget.glyphBottom,
								width: NowPlayingGlyphs.side, height: NowPlayingGlyphs.side)
		// As wide as the text, so short text sits at the left of the window.
		let titleWidth = min(ceil(titleLabel.stringSize.width), window)
		let artistWidth = min(ceil(artistLabel.stringSize.width), window)
		titleLabel.frame = NSRect(x: origin, y: NowPlayingWidget.titleBottom, width: titleWidth, height: NowPlayingWidget.labelHeight)
		artistLabel.frame = NSRect(x: origin, y: NowPlayingWidget.artistBottom, width: artistWidth, height: NowPlayingWidget.labelHeight)
		progressView.frame = NSRect(x: origin, y: NowPlayingWidget.progressBottom, width: window, height: NowPlayingWidget.progressHeight)
	}

	private func updateProgress() {
		progressUpdates += 1
		guard let track = state.track else {
			progressView.fraction = 0
			progressView.isLive = false
			return
		}
		progressView.fraction = NowPlayingWidget.progressFraction(position: source.position(at: now()), duration: track.duration)
		progressView.isLive = state.isPlaying
	}

	private func setMuted(_ muted: Bool) {
		guard muted != isMuted else {
			return
		}
		isMuted = muted
		if state.track != nil {
			layoutText()
		}
	}

	// MARK: Running

	/// Runs only while the row is active and the widget's view is on it (in a window).
	private func updateRunning() {
		if activity.isActive && view?.window != nil {
			start()
		} else {
			stop()
		}
	}

	private func start() {
		guard !isRunning else {
			return
		}
		isRunning = true
		isMuted = muteSource.isMuted
		muteSubscription = muteSource.observe { [weak self] muted in
			self?.onMain { $0.setMuted(muted) }
		}
		trackChangeObserver = notificationCenter.addObserver(
			forName: .nowPlayingTrackDidChange, object: nil, queue: nil) { [weak self] note in
			guard let track = note.object as? NowPlayingTrack else {
				return
			}
			self?.onMain { $0.trackDidChange(track) }
		}
		sourceSubscription = source.observe { [weak self] state in
			self?.onMain { $0.show(state) }
		}
		show(source.state)
	}

	private func stop() {
		guard isRunning else {
			return
		}
		isRunning = false
		sourceSubscription?.cancel()
		sourceSubscription = nil
		muteSubscription?.cancel()
		muteSubscription = nil
		if let trackChangeObserver {
			notificationCenter.removeObserver(trackChangeObserver)
		}
		trackChangeObserver = nil
		progressTimer?.cancel()
		progressTimer = nil
		titleLabel.pause()
		artistLabel.pause()
	}

	/// One redraw a second while playing on an active row; none with Reduce Motion.
	private func armProgress() {
		progressTimer?.cancel()
		progressTimer = nil
		guard isRunning, state.isPlaying, !reduceMotion() else {
			return
		}
		progressTimer = scheduler.after(NowPlayingWidget.progressIntervalMs) { [weak self] in
			self?.progressTick()
		}
	}

	private func progressTick() {
		updateProgress()
		armProgress()
	}

	// MARK: Actions

	@objc private func previous() {
		source.send(.previous)
	}

	@objc private func playPause() {
		source.send(.playPause)
	}

	@objc private func next() {
		source.send(.next)
	}

	@objc private func allow() {
		if let url = NowPlayingWidget.automationSettingsURL {
			openURL(url)
		}
	}

	// MARK: Observers

	private func observe() {
		activityObserver = activity.notificationCenter.addObserver(
			forName: .rowActivityDidChange, object: activity, queue: nil) { [weak self] _ in
			self?.onMain { $0.updateRunning() }
		}
		workspaceObserver = workspaceCenter.addObserver(
			forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
			self?.onMain { $0.armProgress() }
		}
		// Preferences post `.shouldReloadRow` after a layout change (and other changes); the
		// widget re-reads its settings then, so the layout applies without a new widget.
		for name in [NSNotification.Name.spotifyCoversDidChange, .launcherAppsDidChange, .shouldReloadRow,
					 .discordVoiceStatusDidChange] {
			settingsObservers.append(notificationCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
				self?.onMain { $0.settingsDidChange() }
			})
		}
	}

	/// Notifications may arrive on any thread; the views and the timer live on main.
	private func onMain(_ block: @escaping (NowPlayingWidget) -> Void) {
		if Thread.isMainThread {
			block(self)
		} else {
			DispatchQueue.main.async { [weak self] in
				if let self {
					block(self)
				}
			}
		}
	}

}
