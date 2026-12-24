//
//  NowPlayingWidget.swift
//  Touchbar Customizations
//
//  Spotify's track on the Touch Bar: title over artist in Silkscreen, a thin
//  progress line under them, a muted-speaker glyph while the output is muted, and
//  previous / play-pause / next glyph buttons. Zero width while nothing plays;
//  ALLOW while Spotify may not be controlled. Nothing runs while the row is inactive.
//  With the cover switch (Manage widgets… › Now Playing) on, a 30 pt pixelated album cover sits first ("?"
//  until it is ready); it is fetched only when the track changes. With the lyrics switch on, the
//  track's synced lyrics are looked up when it changes, and a ♪ button after the next button
//  opens them over the whole bar; its hit area is always reserved, so nothing moves.
//

import AppKit
import Combine
import PockKit

extension NSNotification.Name {
	/// The "Show Spotify album covers" switch (Manage widgets… › Now Playing) changed.
	static let spotifyCoversDidChange = NSNotification.Name("spotifyCoversDidChange")
	/// The "Show lyrics (looks them up online)" switch (Manage widgets… › Now Playing) changed.
	static let nowPlayingLyricsDidChange = NSNotification.Name("nowPlayingLyricsDidChange")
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
	/// The glyph's colour when not pressed; redraws when it changes.
	var color: PixelColor {
		didSet { if color != oldValue { showGlyph() } }
	}
	private let pressedColor: PixelColor
	private(set) var glyph: [String] = []
	/// Whether the pressed colour is drawn; redraws only when it changes.
	private var showsPressed = false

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
		(cell as? PressReportingButtonCell)?.onPressChange = { [weak self] pressed in
			guard let self, pressed != self.showsPressed else { return }
			self.showsPressed = pressed
			self.showGlyph()
		}
		setGlyph(glyph)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override var isFlipped: Bool {
		return false
	}

	/// The glyph's size in points: its rows at 2 pt per pixel.
	var glyphSize: NSSize {
		let ppp = CGFloat(NowPlayingGlyphs.pointsPerPixel)
		return NSSize(width: CGFloat(glyph.map(\.count).max() ?? 0) * ppp, height: CGFloat(glyph.count) * ppp)
	}

	/// Puts the glyph at `x` (button coordinates), centred on the bar's height: y = 8 pt for a
	/// 14 pt glyph, 6 pt for an 18 pt one.
	func placeGlyph(at x: CGFloat) {
		let size = glyphSize
		glyphView.frame = NSRect(x: x, y: ((NowPlayingWidget.height - size.height) / 2).rounded(.down),
								 width: size.width, height: size.height)
	}

	func setGlyph(_ rows: [String]) {
		guard rows != glyph else {
			return
		}
		glyph = rows
		showGlyph()
	}

	/// The pressed colour follows the touch (and the screen-edge mouse); see
	/// `PressReportingButtonCell`.
	override class var cellClass: AnyClass? {
		get { PressReportingButtonCell.self }
		set { /* fixed: the pressed colour needs the reporting cell */ }
	}

	private func showGlyph() {
		glyphView.image = NowPlayingGlyphs.image(glyph, color: showsPressed ? pressedColor : color)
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
	/// The widget's width with covers off, per layout. These never change (`RowBudget` counts
	/// them); the text window and the four controls share each one.
	/// Full width, where there is room.
	static let wideSpan: CGFloat = 330
	/// Full width while Discord's voice status is on, so the row still fits.
	static let voiceStatusSpan: CGFloat = 222
	/// Next to the Control Strip (Gary: room for his Launcher apps).
	static let stripSpan: CGFloat = 186
	/// Next to the Control Strip with 8 or more Launcher apps, so the buddy is never shed.
	static let narrowSpan: CGFloat = 170
	/// The cover: 15 x 15 pixels at 2 pt, then a 6 pt gap before the text.
	static let coverSide: CGFloat = 30
	static let coverGap: CGFloat = 6
	/// Between the text window and the first control's hit area.
	static let controlsGap: CGFloat = 8
	/// ⏮ ⏯ ⏭ ♪: four equal, full-height hit areas side by side, each glyph centred in its own.
	static let controlCount = 4
	/// A fingertip-sized target (Gary: one touch pressed two controls). Each control gets this
	/// much where the text window can stay at least `minTextWindow`; narrower layouts share
	/// what is left equally.
	static let maxTargetWidth: CGFloat = 40
	/// The text window never gets narrower than this.
	static let minTextWindow: CGFloat = 66
	/// The muted glyph and its gap, carved from the end of the text window.
	static let muteWidth: CGFloat = 24
	static let allowWidth: CGFloat = 58
	/// Bottom edge of the muted speaker's 14 pt glyph: rows y = 8...22 pt from the top. The
	/// buttons centre their glyphs (the ♪ at y = 8, the 18 pt transport glyphs at y = 6).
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
	/// Longer titles are cut before rendering; nobody reads past this, even on the widest window.
	static let maxCharacters = 200

	static let automationSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")

	/// How a span is shared: the text window, the 8 pt gap, then four `target`-wide hit areas.
	struct Controls: Equatable {
		let textWindow: CGFloat
		let target: CGFloat
	}

	/// Each control gets `maxTargetWidth` if the text window keeps at least `minTextWindow`;
	/// otherwise the window is `minTextWindow` and the controls share the rest equally.
	static func controls(span: CGFloat) -> Controls {
		let count = CGFloat(controlCount)
		let window = max(minTextWindow, span - controlsGap - count * maxTargetWidth)
		return Controls(textWindow: window, target: (span - controlsGap - window) / count)
	}

	/// The widget's width with covers off: 330 pt in full width, 222 pt there while Discord's
	/// voice status is on; next to the Control Strip 186 pt, or 170 pt with 8 or more Launcher apps.
	static func span(layout: LayoutStyle, launcherApps: Int, voiceStatusOn: Bool = false) -> CGFloat {
		switch layout {
		case .fullWidth:
			return voiceStatusOn ? voiceStatusSpan : wideSpan
		case .withControlStrip:
			return launcherApps >= 8 ? narrowSpan : stripSpan
		}
	}

	static func controls(layout: LayoutStyle, launcherApps: Int, voiceStatusOn: Bool = false) -> Controls {
		return controls(span: span(layout: layout, launcherApps: launcherApps, voiceStatusOn: voiceStatusOn))
	}

	/// The text window (covers on or off; the cover's own 36 pt is added by `width`).
	static func textWindow(layout: LayoutStyle, launcherApps: Int, coversOn: Bool,
						   voiceStatusOn: Bool = false) -> CGFloat {
		return controls(layout: layout, launcherApps: launcherApps, voiceStatusOn: voiceStatusOn).textWindow
	}

	/// The playing width; with covers on, the 30 pt cover and its 6 pt gap come first.
	static func width(layout: LayoutStyle, launcherApps: Int, coversOn: Bool, voiceStatusOn: Bool = false) -> CGFloat {
		return (coversOn ? coverSide + coverGap : 0)
			+ span(layout: layout, launcherApps: launcherApps, voiceStatusOn: voiceStatusOn)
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
		var out = ""
		for character in upper {
			out.append(silkscreenDraws(character) ? character : "?")
		}
		return out
	}

	/// Whether Silkscreen has a glyph for `character` (true when the font can't be loaded,
	/// as `displayText` then draws the text unchanged).
	private static func silkscreenDraws(_ character: Character) -> Bool {
		guard let font = glyphFont else {
			return true
		}
		let units = Array(String(character).utf16)
		var glyphs = [CGGlyph](repeating: 0, count: units.count)
		let found = CTFontGetGlyphsForCharacters(font, units, &glyphs, units.count)
		return found && !glyphs.contains(0)
	}

	/// How a title or artist is drawn.
	enum LabelText: Equatable {
		/// Upper-cased Silkscreen pixel text.
		case pixel(String)
		/// The text as written, in the system font: Silkscreen lacks one of its characters, or
		/// it reads right to left. The whole label switches, so it never shows half `?`.
		case system(String)

		var string: String {
			switch self {
			case .pixel(let text), .system(let text):
				return text
			}
		}

		var isRightToLeft: Bool {
			if case .system(let text) = self {
				return TextDirection.of(text) == .rightToLeft
			}
			return false
		}
	}

	/// Pixel text when Silkscreen draws every character of left-to-right text; the system font
	/// otherwise. Empty and whitespace-only text stays pixel text, as before.
	static func labelText(_ text: String) -> LabelText {
		let cut = String(text.prefix(maxCharacters))
		if cut.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
			return .pixel(displayText(cut))
		}
		let upper = cut.uppercased()
		if TextDirection.of(cut) == .rightToLeft || !upper.allSatisfy(silkscreenDraws) {
			return .system(cut)
		}
		return .pixel(upper)
	}

	/// Which of the two lines a label is.
	enum LabelLine {
		case title, artist
	}

	/// A system-font label's bottom edge and height. Sized by ink, it gets a little more room
	/// than the 12 pt pixel label: the title y 15.5...29 (1 pt under the top edge), the artist
	/// y 2.5...15.5 (0.5 pt above the progress line), so the two never overlap.
	static func systemLabelBottom(_ line: LabelLine) -> CGFloat {
		return line == .title ? 15.5 : 2.5
	}

	static func systemLabelHeight(_ line: LabelLine) -> CGFloat {
		return line == .title ? 13.5 : 13
	}

	/// Where a label's view sits: the pixel text keeps its 12 pt label on the mock's rows.
	static func labelFrame(_ label: LabelText, line: LabelLine) -> (bottom: CGFloat, height: CGFloat) {
		if case .system = label {
			return (systemLabelBottom(line), systemLabelHeight(line))
		}
		return (line == .title ? titleBottom : artistBottom, labelHeight)
	}

	/// The label's image: Silkscreen at 2 pt per pixel, or the system font sized by its ink to
	/// fill the system label's height (`LyricsDrawing.fittedLine`), shrunk only if it would not fit.
	static func labelImage(_ label: LabelText, color: PixelColor, line: LabelLine) -> NSImage {
		switch label {
		case .pixel(let text):
			return PixelText.image(text, font: .regular, pointsPerPixel: 2, color: color,
								   descenderRows: PixelText.descenderRows)
		case .system(let text):
			let height = systemLabelHeight(line)
			return LyricsDrawing.fittedLineImage(text, inkHeight: height, height: height, color: color.nsColor)
		}
	}

	/// Where the system-font glyphs of `text` land in its label image (visible to tests).
	static func systemInk(_ text: String, line: LabelLine) -> CGRect? {
		let height = systemLabelHeight(line)
		let fitted = LyricsDrawing.fittedLine(text, inkHeight: height, height: height, color: .white)
		return fitted.ink.isEmpty ? nil : fitted.ink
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
	/// Opens the lyrics; shown only while the switch is on and the track has synced lyrics. Its
	/// hit area after the next button is kept while it is hidden.
	private let lyricsGlyphButton = NowPlayingGlyphButton(glyph: LyricsGlyphs.button, color: Palette.lavender,
														  pressedColor: Palette.nearWhite, label: "Lyrics")
	var lyricsButton: NSButton { lyricsGlyphButton }

	/// Every view inside the widget.
	var contentViews: [NSView] {
		return [coverView, titleLabel, artistLabel, progressView, muteView, lyricsButton, previousButton, playPauseButton,
				nextButton, allowButton]
	}
	var playPauseGlyph: [String] { playPauseButton.glyph }
	/// The text window less the muted glyph while it shows.
	var visibleTextWindow: CGFloat {
		return textWindow - (isMuted ? NowPlayingWidget.muteWidth : 0)
	}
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
	private let lyricsFetcher: LyricsFetching
	private let lyricsEnabled: () -> Bool
	private let presentLyrics: (Lyrics, NowPlayingTrack) -> Void
	private let dismissLyrics: () -> Void
	/// The last track whose lyrics were asked for, by identity: `answer` is nil while the
	/// request is out, then what came back (nil lyrics after a failure too, so a track is
	/// asked about once).
	private var lyricsLookup: (identity: String, answer: Lyrics??)?
	private var controls: Controls
	private var textWindow: CGFloat { controls.textWindow }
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
	private var renderedText: (title: LabelText, artist: LabelText, playing: Bool)?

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
		 voiceStatusEnabled: @escaping () -> Bool = { Preferences[.discordVoiceStatusEnabled] },
		 lyrics: LyricsFetching = LyricsFetcher.shared,
		 lyricsEnabled: @escaping () -> Bool = { Preferences[.nowPlayingLyricsEnabled] },
		 presentLyrics: ((Lyrics, NowPlayingTrack) -> Void)? = nil,
		 dismissLyrics: @escaping () -> Void = { LyricsTouchBarController.current?.dismiss() }) {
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
		self.lyricsFetcher = lyrics
		self.lyricsEnabled = lyricsEnabled
		self.presentLyrics = presentLyrics ?? { [source] lyrics, track in
			LyricsTouchBarController.present(lyrics: lyrics, track: track, source: source)
		}
		self.dismissLyrics = dismissLyrics
		let coversOn = coversEnabled()
		self.coversOn = coversOn
		self.controls = NowPlayingWidget.controls(layout: layoutStyle(), launcherApps: launcherAppCount(),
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
		lyricsGlyphButton.target = self
		lyricsGlyphButton.action = #selector(openLyrics)

		contentViews.forEach { container.addSubview($0) }
		container.setAccessibilityElement(true)
		container.setAccessibilityRole(.group)
		container.setAccessibilityLabel(customizationLabel)
		view = container
	}

	/// ⏮ ⏯ ⏭ ♪ get equal, adjacent, full-height hit areas from 8 pt after the text window to
	/// the widget's end, each glyph centred in its own. A touch on a shared edge belongs to the
	/// right-hand area only (frames are half-open). Nothing here depends on whether the ♪ shows.
	private func layoutControls() {
		let start = textOrigin + textWindow + NowPlayingWidget.controlsGap
		let target = controls.target
		for (index, button) in [previousButton, playPauseButton, nextButton, lyricsGlyphButton].enumerated() {
			button.frame = NSRect(x: start + CGFloat(index) * target, y: 0, width: target, height: NowPlayingWidget.height)
			button.placeGlyph(at: (target - button.glyphSize.width) / 2)
		}
	}

	/// The cover switch, the Launcher list or the layout changed: new text window, cover
	/// on or off.
	private func settingsDidChange() {
		coversOn = coversEnabled()
		controls = NowPlayingWidget.controls(layout: layoutStyle(), launcherApps: launcherAppCount(),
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
		guard isRunning else {
			return
		}
		lookUpLyrics(for: track)
		guard coversOn else {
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
		widthConstraint.constant = textOrigin + textWindow + NowPlayingWidget.controlsGap
			+ CGFloat(NowPlayingWidget.controlCount) * controls.target
		showCover(for: track)
		allowButton.isHidden = true
		[titleLabel, artistLabel, progressView, previousButton, playPauseButton, nextButton].forEach { $0.isHidden = false }
		let title = NowPlayingWidget.labelText(track.title)
		let artist = NowPlayingWidget.labelText(track.artist)
		if renderedText?.title != title || renderedText?.artist != artist || renderedText?.playing != playing {
			renderedText = (title, artist, playing)
			titleLabel.isRightToLeft = title.isRightToLeft
			titleLabel.textImage = NowPlayingWidget.labelImage(title, color: playing ? Palette.nearWhite : Palette.faceShade,
																 line: .title)
			artistLabel.isRightToLeft = artist.isRightToLeft
			artistLabel.textImage = NowPlayingWidget.labelImage(artist, color: playing ? Palette.lavender : Palette.faceShade,
																  line: .artist)
		}
		shownTitle = title.string
		shownArtist = artist.string
		playPauseButton.setGlyph(playing ? NowPlayingGlyphs.pause : NowPlayingGlyphs.play)
		view.setAccessibilityValue("\(track.title), \(track.artist)")
		updateLyricsButton()
		layoutText()
		updateProgress()
		// Scrolls only while running (the row is active and shows the widget).
		if isRunning {
			titleLabel.resume()
			artistLabel.resume()
		}
	}

	/// Places the labels, the line and the muted glyph in the text window.
	private func layoutText() {
		let window = visibleTextWindow
		let origin = textOrigin
		muteView.isHidden = !(isMuted && state.track != nil)
		muteView.frame = NSRect(x: origin + window + NowPlayingWidget.controlsGap, y: NowPlayingWidget.glyphBottom,
								width: NowPlayingGlyphs.side, height: NowPlayingGlyphs.side)
		// As wide as the text, so short text sits at the left of the window.
		let titleWidth = min(ceil(titleLabel.stringSize.width), window)
		let artistWidth = min(ceil(artistLabel.stringSize.width), window)
		let title = NowPlayingWidget.labelFrame(renderedText?.title ?? .pixel(""), line: .title)
		let artist = NowPlayingWidget.labelFrame(renderedText?.artist ?? .pixel(""), line: .artist)
		titleLabel.frame = NSRect(x: origin, y: title.bottom, width: titleWidth, height: title.height)
		artistLabel.frame = NSRect(x: origin, y: artist.bottom, width: artistWidth, height: artist.height)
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

	// MARK: Lyrics

	/// What is known about `track`'s lyrics without asking: `.some(lyrics)`, `.some(nil)` for
	/// none (or the switch is off), nil while not known yet.
	private func knownLyrics(for track: NowPlayingTrack) -> Lyrics?? {
		guard lyricsEnabled() else {
			return .some(nil)
		}
		if let cached = lyricsFetcher.cachedLyrics(for: track) {
			return cached
		}
		if let lookup = lyricsLookup, lookup.identity == TrackChangeDetector.identity(of: track) {
			return lookup.answer
		}
		return nil
	}

	/// Asks the fetcher about `track` once, unless the answer is known or a request for it is
	/// already out, and returns what is known now. Every answer that comes later updates the
	/// button and reaches the open lyrics through `lyricsDidResolve`.
	@discardableResult
	private func lookUpLyrics(for track: NowPlayingTrack) -> Lyrics?? {
		if let known = knownLyrics(for: track) {
			return known
		}
		let identity = TrackChangeDetector.identity(of: track)
		if lyricsLookup?.identity == identity {
			// The request is out: its answer comes through the completion.
			return nil
		}
		lyricsLookup = (identity, nil)
		var returned = false
		var immediate: Lyrics??
		lyricsFetcher.lyrics(for: track) { [weak self] lyrics in
			guard let self else {
				return
			}
			if self.lyricsLookup?.identity == identity {
				self.lyricsLookup = (identity, .some(lyrics))
			}
			guard returned else {
				// Answered before `lyrics(for:)` returned: the caller gets it as the result.
				immediate = .some(lyrics)
				return
			}
			self.updateLyricsButton()
			LyricsTouchBarController.current?.lyricsDidResolve(lyrics, for: track)
		}
		returned = true
		if let immediate {
			updateLyricsButton()
			return immediate
		}
		return nil
	}

	/// Shows the ♪ button while the playing track has lyrics; red while they are open. Its slot
	/// stays reserved either way, so nothing else is laid out again.
	private func updateLyricsButton() {
		lyricsGlyphButton.color = LyricsTouchBarController.current != nil ? Palette.red : Palette.lavender
		var shows = false
		if let track = state.track, case .some(.some) = knownLyrics(for: track) {
			shows = true
		}
		lyricsGlyphButton.isHidden = !shows
	}

	/// The switch changed: off forgets every lookup and closes the lyrics; on (Gary's consent)
	/// looks up the track already playing or paused, once, while the row is active.
	private func lyricsSwitchDidChange() {
		if !lyricsEnabled() {
			lyricsLookup = nil
			dismissLyrics()
			lyricsFetcher.clearCache()
		} else if isRunning, let track = state.track {
			lookUpLyrics(for: track)
		}
		updateLyricsButton()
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

	/// Opens the playing track's lyrics over the bar, and answers the open lyrics' questions
	/// about later tracks from the same lookups.
	@objc private func openLyrics() {
		guard let track = state.track, case .some(.some(let lyrics)) = knownLyrics(for: track) else {
			return
		}
		presentLyrics(lyrics, track)
		LyricsTouchBarController.current?.lyricsForNewTrack = { [weak self] track in
			guard let self else {
				return .some(nil)
			}
			return self.lookUpLyrics(for: track)
		}
		updateLyricsButton()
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
		settingsObservers.append(notificationCenter.addObserver(forName: .nowPlayingLyricsDidChange, object: nil,
																queue: nil) { [weak self] _ in
			self?.onMain { $0.lyricsSwitchDidChange() }
		})
		settingsObservers.append(notificationCenter.addObserver(forName: .lyricsViewDidChange, object: nil,
																queue: nil) { [weak self] _ in
			self?.onMain { $0.updateLyricsButton() }
		})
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
