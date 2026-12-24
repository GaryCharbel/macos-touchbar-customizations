//
//  LyricsView.swift
//  Touchbar Customizations
//
//  The full-bar lyrics view, style C ("the buddy sings"): the close cross, the buddy
//  bobbing to the music with red notes rising, the previous line in hood violet and
//  the current line near-white, bouncing in from the right (from the left for
//  right-to-left lines). Core Animation does the motion; the only timer is the buddy's
//  500 ms bob, and it runs only between `start()` and `stop()`, while the music plays,
//  the row is active and Reduce Motion is off.
//

import AppKit
import Combine

final class LyricsView: NSView {

	// MARK: Layout (points, origin bottom-left), from the approved mock

	static let height: CGFloat = 30
	/// The close cross is centred in x 0...40.
	static let closeWidth: CGFloat = 40
	/// The buddy at its native size (30 x 15 sprite pixels, 2 pt each).
	static let buddyFrame = NSRect(x: 48, y: 0, width: 60, height: 30)
	/// Note origins: just right of the buddy (its sprite ends at x 108), so they never cover the
	/// crown, the head or the sprite's own note in any frame; low enough that the top of their
	/// rise (y 6 + 14 + 8 = 28) stays 2 pt under the bar's top edge.
	static let noteOrigins = [CGPoint(x: 110, y: 6), CGPoint(x: 128, y: 6)]
	/// Where the previous line (or a long current line) starts, 10 pt after the notes.
	static let lineStart: CGFloat = 152
	/// The current line ends this far from the right edge (x 1077 on the full bar).
	static let endInset: CGFloat = 8
	/// Between the previous line and the current one.
	static let lineGap: CGFloat = 16
	/// Narrower than this, the previous line is left out.
	static let minPreviousWidth: CGFloat = 24
	static let cross = ["#...#", ".#.#.", "..#..", ".#.#.", "#...#"]

	// MARK: Motion

	static let bobMs = 500
	/// The two `.music` frames the buddy alternates between (down, up). Both leave the sprite's
	/// top row empty (frames 1 and 3 stretch the crown into it, against the bar's top edge), so
	/// the bob is the sprite's own note and a 1 pt lift of the up frame.
	static let bobFrames = [0, 2]
	/// How far the up frame is lifted: its ink then spans y 1...29, the down frame's y 0...28.
	static let bobLift: CGFloat = 1
	/// The frame shown with Reduce Motion (the down frame, at rest).
	static let stillFrame = bobFrames[0]
	static let bounceDuration: CFTimeInterval = 0.25
	static let fadeDuration: CFTimeInterval = 0.4
	static let noteRiseDuration: CFTimeInterval = 1.5
	static let noteRise: CGFloat = 8
	/// How far a new line starts from where it lands.
	static let entryOffset: CGFloat = 48
	/// How far an old line drifts as it fades.
	static let fadeDrift: CGFloat = 8
	/// A line too long for the bar scrolls once at this speed (points per second), after a
	/// short hold.
	static let scrollSpeed: CGFloat = 30
	static let scrollHold: CFTimeInterval = 0.6

	static let entryKey = "lyrics.entry"
	static let fadeKey = "lyrics.fade"
	static let scrollKey = "lyrics.scroll"
	static let riseKey = "lyrics.rise"

	// MARK: State

	/// The lines shown. Setting it clears the lines on screen; the next `show` draws.
	var lyrics: Lyrics {
		didSet {
			hasShown = false
			removeLines()
		}
	}

	var reduceMotion: Bool {
		didSet {
			if reduceMotion != oldValue {
				updateMotion()
			}
		}
	}

	/// Called when the cross is tapped.
	var onClose: () -> Void = {}

	let closeButton = NSButton(frame: NSRect(x: 0, y: 0, width: LyricsView.closeWidth, height: LyricsView.height))
	/// Holds every layer below, so pausing freezes them all at once.
	let contentLayer = CALayer()
	let buddyLayer = CALayer()
	let noteLayers: [CALayer] = LyricsView.noteOrigins.map { _ in CALayer() }
	/// The current line's image layer (inside its clipping container), if a line shows.
	private(set) var currentLineLayer: CALayer?
	private(set) var previousLineLayer: CALayer?
	/// What moves and fades for each line: the line itself, or the clip holding a long one.
	private var currentContainer: CALayer?
	private var previousContainer: CALayer?
	private(set) var shownIndex: Int?
	/// The `.music` frame on screen.
	private(set) var bobFrame = LyricsView.bobFrames[1]
	private(set) var isStarted = false
	private(set) var isPaused = false

	private let barWidth: CGFloat
	private let scheduler: BuddyScheduling
	private let activity: RowActivity
	private var hasShown = false
	private var bobTimer: Cancellable?
	private var activityObserver: NSObjectProtocol?
	/// Moving only while started, playing, on an active row.
	private var isMoving: Bool { isStarted && !isPaused && activity.isActive }

	init(lyrics: Lyrics, width: CGFloat, scheduler: BuddyScheduling, activity: RowActivity, reduceMotion: Bool) {
		self.lyrics = lyrics
		self.barWidth = width
		self.scheduler = scheduler
		self.activity = activity
		self.reduceMotion = reduceMotion
		super.init(frame: NSRect(x: 0, y: 0, width: width, height: LyricsView.height))
		build()
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	deinit {
		bobTimer?.cancel()
		if let activityObserver {
			activity.notificationCenter.removeObserver(activityObserver)
		}
	}

	override var intrinsicContentSize: NSSize {
		return NSSize(width: barWidth, height: LyricsView.height)
	}

	// MARK: Building

	private func build() {
		wantsLayer = true
		without {
			contentLayer.frame = bounds
			layer?.addSublayer(contentLayer)

			buddyLayer.frame = LyricsView.buddyFrame
			buddyLayer.magnificationFilter = .nearest
			contentLayer.addSublayer(buddyLayer)
			showBuddy(frame: bobFrame)

			let note = LyricsGlyphs.image(LyricsGlyphs.note, color: Palette.red.nsColor)
			for (layer, origin) in zip(noteLayers, LyricsView.noteOrigins) {
				setImage(note, on: layer)
				layer.frame = NSRect(origin: origin, size: note.size)
				contentLayer.addSublayer(layer)
			}
		}

		let cross = LyricsGlyphs.image(LyricsView.cross, color: Palette.lavender.nsColor)
		closeButton.title = ""
		closeButton.isBordered = false
		closeButton.bezelStyle = .regularSquare
		closeButton.setButtonType(.momentaryChange)
		closeButton.imagePosition = .imageOnly
		closeButton.imageScaling = .scaleNone
		closeButton.image = cross
		closeButton.alternateImage = LyricsGlyphs.image(LyricsView.cross, color: Palette.nearWhite.nsColor)
		closeButton.setAccessibilityLabel("Close lyrics")
		closeButton.target = self
		closeButton.action = #selector(close)
		addSubview(closeButton)

		setAccessibilityElement(true)
		setAccessibilityRole(.group)
		setAccessibilityLabel("Lyrics")
		updateMotion()
	}

	@objc private func close() {
		onClose()
	}

	// MARK: Running

	/// Starts the bob and the notes (as motion allows) and follows the row's activity.
	func start() {
		guard !isStarted else {
			return
		}
		isStarted = true
		activityObserver = activity.notificationCenter.addObserver(
			forName: .rowActivityDidChange, object: activity, queue: nil) { [weak self] _ in
			self?.updateMotion()
		}
		updateMotion()
	}

	/// Stops every timer and animation. The lines stay as they are.
	func stop() {
		guard isStarted else {
			return
		}
		isStarted = false
		if let activityObserver {
			activity.notificationCenter.removeObserver(activityObserver)
		}
		activityObserver = nil
		updateMotion()
		without {
			for layer in noteLayers {
				layer.removeAllAnimations()
			}
		}
	}

	/// Paused music: everything freezes where it is, and moves on with the music.
	func setPaused(_ paused: Bool) {
		guard paused != isPaused else {
			return
		}
		isPaused = paused
		updateMotion()
	}

	/// Brings the timer, the frozen layer time and the notes in line with the state.
	private func updateMotion() {
		// Freeze or thaw every animation under the content layer.
		if isMoving, contentLayer.speed == 0 {
			let pausedAt = contentLayer.timeOffset
			contentLayer.speed = 1
			contentLayer.timeOffset = 0
			contentLayer.beginTime = 0
			contentLayer.beginTime = contentLayer.convertTime(CACurrentMediaTime(), from: nil) - pausedAt
		} else if !isMoving, isStarted, contentLayer.speed != 0 {
			let now = contentLayer.convertTime(CACurrentMediaTime(), from: nil)
			contentLayer.speed = 0
			contentLayer.timeOffset = now
		} else if !isStarted, contentLayer.speed == 0 {
			contentLayer.speed = 1
			contentLayer.timeOffset = 0
			contentLayer.beginTime = 0
		}

		without {
			for layer in noteLayers {
				layer.isHidden = reduceMotion
				if reduceMotion {
					layer.removeAllAnimations()
				}
			}
		}
		if isStarted, !reduceMotion, noteLayers.first?.animation(forKey: LyricsView.riseKey) == nil {
			addNoteRise()
		}

		if isMoving, !reduceMotion {
			if bobTimer == nil {
				scheduleBob()
			}
		} else {
			bobTimer?.cancel()
			bobTimer = nil
			if reduceMotion {
				showBuddy(frame: LyricsView.stillFrame)
			}
		}
	}

	private func scheduleBob() {
		bobTimer = scheduler.after(LyricsView.bobMs) { [weak self] in
			guard let self else {
				return
			}
			self.bobTimer = nil
			guard self.isMoving, !self.reduceMotion else {
				return
			}
			let frames = LyricsView.bobFrames
			self.showBuddy(frame: self.bobFrame == frames[0] ? frames[1] : frames[0])
			self.scheduleBob()
		}
	}

	private func showBuddy(frame: Int) {
		bobFrame = frame
		without {
			buddyLayer.contents = BuddyArt.shared?.image(.music, frame)
			buddyLayer.frame.origin.y = LyricsView.buddyFrame.minY + (frame == LyricsView.bobFrames[1] ? LyricsView.bobLift : 0)
		}
	}

	/// The notes float up and fade, one after the other, forever (in the render server).
	private func addNoteRise() {
		let start = contentLayer.convertTime(CACurrentMediaTime(), from: nil)
		for (index, layer) in noteLayers.enumerated() {
			let rise = CABasicAnimation(keyPath: "position.y")
			rise.fromValue = layer.position.y
			rise.toValue = layer.position.y + LyricsView.noteRise
			let fade = CABasicAnimation(keyPath: "opacity")
			fade.fromValue = 1
			fade.toValue = 0
			let group = CAAnimationGroup()
			group.animations = [rise, fade]
			group.duration = LyricsView.noteRiseDuration
			group.repeatCount = .infinity
			group.beginTime = start
			group.timeOffset = LyricsView.noteRiseDuration * Double(index) / Double(noteLayers.count)
			layer.add(group, forKey: LyricsView.riseKey)
		}
	}

	// MARK: Lines

	/// Shows line `lineIndex` (nil: before the first line) as the current line, and the
	/// line before it as the previous one. An empty line is an instrumental gap: both go.
	func show(lineIndex: Int?) {
		if hasShown, lineIndex == shownIndex {
			return
		}
		hasShown = true
		shownIndex = lineIndex
		let text = self.text(at: lineIndex)
		setAccessibilityValue(text.isEmpty ? nil : text)

		// Frozen (paused, inactive row, not started), animations would never run: the new
		// line would stay invisible and the old one would never leave. Swap at once instead.
		let animate = !reduceMotion && isMoving
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		for old in [currentContainer, previousContainer].compactMap({ $0 }) {
			fadeOut(old, animate: animate)
		}
		currentContainer = nil
		previousContainer = nil
		currentLineLayer = nil
		previousLineLayer = nil
		if !text.isEmpty, let currentX = addCurrent(text, animate: animate), let index = lineIndex {
			let before = self.text(at: index - 1)
			if !before.isEmpty {
				addPrevious(before, available: currentX - LyricsView.lineGap - LyricsView.lineStart, animate: animate)
			}
		}
		CATransaction.commit()
	}

	private func text(at index: Int?) -> String {
		guard let index, lyrics.lines.indices.contains(index) else {
			return ""
		}
		return lyrics.lines[index].text
	}

	private var lineEnd: CGFloat { barWidth - LyricsView.endInset }

	/// Adds the current line; returns its left edge, or nil when it fills the space (and scrolls).
	private func addCurrent(_ text: String, animate: Bool) -> CGFloat? {
		let rtl = TextDirection.of(text) == .rightToLeft
		let space = lineEnd - LyricsView.lineStart
		let (image, needsScroll) = LyricsDrawing.lineImage(text, color: Palette.nearWhite.nsColor, maxWidth: space)
		let line = makeLine(image)
		let container: CALayer
		if needsScroll {
			// Clipped to the space after the buddy; starts at the line's beginning and
			// scrolls once to its end.
			container = makeClip(x: LyricsView.lineStart, width: space, rightToLeft: rtl)
			container.addSublayer(line)
			let first = rtl ? space - image.size.width : 0
			let last = rtl ? 0 : space - image.size.width
			line.frame.origin.x = animate ? last : first
			if animate {
				let scroll = CABasicAnimation(keyPath: "position.x")
				scroll.fromValue = line.position.x + (first - last)
				scroll.toValue = line.position.x
				scroll.beginTime = contentLayer.convertTime(CACurrentMediaTime(), from: nil)
					+ LyricsView.bounceDuration + LyricsView.scrollHold
				scroll.duration = CFTimeInterval(abs(first - last) / LyricsView.scrollSpeed)
				scroll.fillMode = .backwards
				line.add(scroll, forKey: LyricsView.scrollKey)
			}
		} else {
			container = line
			container.name = rtl ? LyricsView.rightToLeftName : nil
			line.frame.origin.x = lineEnd - image.size.width
		}
		contentLayer.addSublayer(container)
		currentContainer = container
		currentLineLayer = line

		if animate {
			// Bounces in from the right; mirrored (from the left) for right-to-left.
			let spring = CASpringAnimation(keyPath: "position.x")
			spring.mass = 1
			spring.stiffness = 900
			spring.damping = 30
			spring.fromValue = container.position.x + (rtl ? -LyricsView.entryOffset : LyricsView.entryOffset)
			spring.toValue = container.position.x
			spring.duration = spring.settlingDuration
			container.add(spring, forKey: LyricsView.entryKey)
			container.add(appear(LyricsView.bounceDuration), forKey: LyricsView.fadeKey)
		}
		return needsScroll ? nil : container.frame.minX
	}

	private func addPrevious(_ text: String, available: CGFloat, animate: Bool) {
		guard available >= LyricsView.minPreviousWidth else {
			return
		}
		let rtl = TextDirection.of(text) == .rightToLeft
		let (image, needsScroll) = LyricsDrawing.lineImage(text, color: Palette.hood.nsColor, maxWidth: available)
		let line = makeLine(image)
		let container: CALayer
		if needsScroll {
			// Clipped, keeping the line's beginning in view (its right end for right-to-left).
			container = makeClip(x: LyricsView.lineStart, width: available, rightToLeft: rtl)
			container.addSublayer(line)
			line.frame.origin.x = rtl ? available - image.size.width : 0
		} else {
			container = line
			container.name = rtl ? LyricsView.rightToLeftName : nil
			line.frame.origin.x = LyricsView.lineStart
		}
		contentLayer.addSublayer(container)
		previousContainer = container
		previousLineLayer = line
		if animate {
			container.add(appear(LyricsView.fadeDuration), forKey: LyricsView.fadeKey)
		}
	}

	private func appear(_ duration: CFTimeInterval) -> CABasicAnimation {
		let fade = CABasicAnimation(keyPath: "opacity")
		fade.fromValue = 0
		fade.toValue = 1
		fade.duration = duration
		return fade
	}

	/// The image in a layer of its size, centred vertically in the bar (x is set by the caller).
	private func makeLine(_ image: NSImage) -> CALayer {
		let line = CALayer()
		setImage(image, on: line)
		line.frame = NSRect(x: 0, y: (LyricsView.height - image.size.height) / 2,
							width: image.size.width, height: image.size.height)
		return line
	}

	/// A full-height clipping container.
	private func makeClip(x: CGFloat, width: CGFloat, rightToLeft: Bool) -> CALayer {
		let clip = CALayer()
		clip.masksToBounds = true
		clip.frame = NSRect(x: x, y: 0, width: width, height: LyricsView.height)
		clip.name = rightToLeft ? LyricsView.rightToLeftName : nil
		return clip
	}

	private static let rightToLeftName = "rtl"

	/// Fades a line out (drifting left, or right for right-to-left), then removes it.
	private func fadeOut(_ layer: CALayer, animate: Bool) {
		guard animate else {
			layer.removeFromSuperlayer()
			return
		}
		let drift = layer.name == LyricsView.rightToLeftName ? LyricsView.fadeDrift : -LyricsView.fadeDrift
		CATransaction.begin()
		CATransaction.setCompletionBlock { [weak layer] in
			layer?.removeFromSuperlayer()
		}
		let fade = CABasicAnimation(keyPath: "opacity")
		fade.fromValue = layer.presentation()?.opacity ?? 1
		fade.toValue = 0
		let move = CABasicAnimation(keyPath: "position.x")
		move.fromValue = layer.position.x
		move.toValue = layer.position.x + drift
		let group = CAAnimationGroup()
		group.animations = [fade, move]
		group.duration = LyricsView.fadeDuration
		layer.removeAnimation(forKey: LyricsView.entryKey)
		layer.opacity = 0
		layer.position.x += drift
		layer.add(group, forKey: LyricsView.fadeKey)
		CATransaction.commit()
	}

	private func removeLines() {
		without {
			currentContainer?.removeFromSuperlayer()
			previousContainer?.removeFromSuperlayer()
		}
		currentContainer = nil
		previousContainer = nil
		currentLineLayer = nil
		previousLineLayer = nil
		shownIndex = nil
		setAccessibilityValue(nil)
	}

	// MARK: Helpers

	private func setImage(_ image: NSImage, on layer: CALayer) {
		let scale = image.recommendedLayerContentsScale(LyricsView.backingScale)
		layer.contents = image.layerContents(forContentsScale: scale)
		layer.contentsScale = scale
		layer.magnificationFilter = .nearest
	}

	/// The Touch Bar is a 2x display.
	private static let backingScale: CGFloat = 2

	/// Runs `changes` with implicit animations off.
	private func without(_ changes: () -> Void) {
		CATransaction.begin()
		CATransaction.setDisableActions(true)
		changes()
		CATransaction.commit()
	}

}
