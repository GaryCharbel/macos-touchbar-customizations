//
//  VolumeBarView.swift
//  Touchbar Customizations
//
//  The 16-step pixel bar: a filled step is a block 6 pt tall (y = 12...18 pt), an
//  empty step a dash 2 pt tall (y = 14...16 pt). No system slider, no thumb, no box.
//  Takes direct touches over the full 30 pt height and reports them in widget
//  coordinates. Redraws only when the level, the colours or the style change.
//

import AppKit

enum VolumeTouchPhase {
	case began, moved, ended, cancelled
}

/// Which colours the filled steps use.
enum VolumeBarTone: Equatable {
	/// Lavender blocks.
	case idle
	/// Red blocks: the volume is changing.
	case changing
	/// Dim violet blocks: the remembered level while muted.
	case muted
	/// No blocks, only dashes: the volume can't be set (or there is no device).
	case unavailable
}

final class VolumeBarView: NSView {

	/// The hit area starts at x = 26 in the widget, half-way through the gap; the bar
	/// itself is drawn from x = 30.
	static let hitStart: CGFloat = 26
	static let inset: CGFloat = VolumeSteps.barStart - hitStart
	static let blockBottom: CGFloat = 12
	static let blockHeight: CGFloat = 6
	static let dashBottom: CGFloat = 14
	static let dashHeight: CGFloat = 2

	/// `(phase, x)` with x in widget coordinates.
	var onTouch: ((VolumeTouchPhase, CGFloat) -> Void)?
	/// VoiceOver's swipe up and down; return false when not adjustable.
	var onIncrement: (() -> Bool)?
	var onDecrement: (() -> Bool)?

	private(set) var style: VolumeStyle = .wide
	private(set) var level = 0
	private(set) var tone: VolumeBarTone = .idle
	/// Times a redraw was asked for (visible to tests).
	private(set) var invalidations = 0
	private var activeTouch: (NSCopying & NSObjectProtocol)?
	/// The tracked touch's last x (view coordinates), for cancelling a lost touch.
	private var lastX: CGFloat = 0

	var barWidth: CGFloat { style.barWidth }
	var filledCount: Int { tone == .unavailable ? 0 : level }
	var filledColor: PixelColor? {
		switch tone {
		case .idle: return Palette.lavender
		case .changing: return Palette.red
		case .muted: return Palette.hood
		case .unavailable: return nil
		}
	}
	var emptyColor: PixelColor { Palette.hoodShade }

	override init(frame frameRect: NSRect) {
		super.init(frame: frameRect)
		allowedTouchTypes = [.direct]
		setAccessibilityElement(true)
		setAccessibilityRole(.slider)
		setAccessibilityLabel("Volume")
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override var isFlipped: Bool {
		return false
	}

	func update(style: VolumeStyle, level: Int, tone: VolumeBarTone) {
		let level = min(VolumeSteps.count, max(0, level))
		guard style != self.style || level != self.level || tone != self.tone else {
			return
		}
		self.style = style
		self.level = level
		self.tone = tone
		invalidations += 1
		needsDisplay = true
	}

	override func draw(_ dirtyRect: NSRect) {
		guard let context = NSGraphicsContext.current?.cgContext, style.segmentWidth > 0 else {
			return
		}
		context.setShouldAntialias(false)
		let segment = style.segmentWidth
		let filled = filledCount
		for step in 0..<VolumeSteps.count {
			let x = VolumeBarView.inset + CGFloat(step) * (segment + VolumeStyle.gap)
			if step < filled, let color = filledColor {
				context.setFillColor(color.cgColor)
				context.fill(NSRect(x: x, y: VolumeBarView.blockBottom, width: segment, height: VolumeBarView.blockHeight))
			} else {
				context.setFillColor(emptyColor.cgColor)
				context.fill(NSRect(x: x, y: VolumeBarView.dashBottom, width: segment, height: VolumeBarView.dashHeight))
			}
		}
	}

	// MARK: Touches

	/// A slide cut short by leaving the row starts fresh next time.
	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		activeTouch = nil
	}

	override func touchesBegan(with event: NSEvent) {
		guard let touch = event.touches(matching: .began, in: self).first else {
			return
		}
		let touching = event.touches(matching: .touching, in: self).map(\.identity)
		touchBegan(identity: touch.identity, x: touch.location(in: self).x, touching: touching)
	}

	override func touchesMoved(with event: NSEvent) {
		for touch in event.touches(matching: .moved, in: self) {
			touchMoved(identity: touch.identity, x: touch.location(in: self).x)
		}
	}

	override func touchesEnded(with event: NSEvent) {
		for touch in event.touches(matching: .ended, in: self) {
			touchEnded(identity: touch.identity, x: touch.location(in: self).x, cancelled: false)
		}
	}

	override func touchesCancelled(with event: NSEvent) {
		for touch in event.touches(matching: .cancelled, in: self) {
			touchEnded(identity: touch.identity, x: touch.location(in: self).x, cancelled: true)
		}
	}

	// The finger that started the slide is tracked by identity; other fingers are ignored.
	// x is in this view's coordinates; `onTouch` gets widget coordinates.

	/// `touching`: every touch still on the view. A tracked touch that is no longer among
	/// them lost its end; it is cancelled before the new one is taken.
	func touchBegan(identity: NSCopying & NSObjectProtocol, x: CGFloat, touching: [NSCopying & NSObjectProtocol]) {
		if let activeTouch, !touching.contains(where: { $0.isEqual(activeTouch) }) {
			self.activeTouch = nil
			onTouch?(.cancelled, lastX + frame.minX)
		}
		guard activeTouch == nil else {
			return
		}
		activeTouch = identity
		lastX = x
		onTouch?(.began, x + frame.minX)
	}

	func touchMoved(identity: NSCopying & NSObjectProtocol, x: CGFloat) {
		guard let activeTouch, activeTouch.isEqual(identity) else {
			return
		}
		lastX = x
		onTouch?(.moved, x + frame.minX)
	}

	func touchEnded(identity: NSCopying & NSObjectProtocol, x: CGFloat, cancelled: Bool) {
		guard let activeTouch, activeTouch.isEqual(identity) else {
			return
		}
		self.activeTouch = nil
		onTouch?(cancelled ? .cancelled : .ended, x + frame.minX)
	}

	// MARK: Accessibility

	override func accessibilityPerformIncrement() -> Bool {
		return onIncrement?() ?? false
	}

	override func accessibilityPerformDecrement() -> Bool {
		return onDecrement?() ?? false
	}

}
