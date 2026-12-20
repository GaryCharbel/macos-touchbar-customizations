//
//  PixelCheckbox.swift
//  Touchbar Customizations
//
//  A checkbox drawn on the 2 pt grid: a 10 x 10 pt lavender outline (5 x 5 cells) with a
//  near-white check inside when on, empty when off, dim when disabled. The title is Silkscreen
//  16 pt beside it. For VoiceOver it is a checkbox whose value is 1 or 0.
//

import AppKit

final class PixelCheckbox: NSControl {

	/// L lavender (box), W near-white (check), . empty. 5 x 5 cells of 2 pt.
	enum Grids {
		static let on = [
			"LLLLL",
			"L..WL",
			"LW.WL",
			"L.W.L",
			"LLLLL",
		]
		static let off = [
			"LLLLL",
			"L...L",
			"L...L",
			"L...L",
			"LLLLL",
		]
	}

	static let cell: CGFloat = 2
	static let gap: CGFloat = 8

	var title: String {
		didSet {
			setAccessibilityLabel(title)
			invalidateIntrinsicContentSize()
			needsDisplay = true
		}
	}

	let titleFont = PixelFont.regular.nsFont(size: 16)

	var state: NSControl.StateValue = .off {
		didSet {
			guard state != oldValue else { return }
			needsDisplay = true
			NSAccessibility.post(element: self, notification: .valueChanged)
		}
	}

	override var isEnabled: Bool {
		didSet { needsDisplay = true }
	}

	init(title: String) {
		self.title = title
		super.init(frame: .zero)
		setAccessibilityElement(true)
		setAccessibilityRole(.checkBox)
		setAccessibilityLabel(title)
		setFrameSize(intrinsicContentSize)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	var currentGrid: [String] {
		state == .on ? Grids.on : Grids.off
	}

	private var boxSide: CGFloat { CGFloat(Grids.on.count) * Self.cell }

	private var titleAttributes: [NSAttributedString.Key: Any] {
		[.font: titleFont, .foregroundColor: (isEnabled ? Palette.nearWhite : Palette.faceShade).nsColor]
	}

	override var intrinsicContentSize: NSSize {
		let text = (title as NSString).size(withAttributes: titleAttributes)
		return NSSize(width: boxSide + Self.gap + ceil(text.width), height: max(boxSide, ceil(text.height)))
	}

	override func draw(_ dirtyRect: NSRect) {
		let grid = currentGrid
		let box = isEnabled ? Palette.lavender : Palette.hoodShade
		let originY = ((bounds.height - boxSide) / 2).rounded(.down)
		for (row, line) in grid.enumerated() {
			for (column, cell) in line.enumerated() {
				let color: PixelColor
				switch cell {
				case "L": color = box
				case "W": color = isEnabled ? Palette.nearWhite : Palette.faceShade
				default: continue
				}
				color.nsColor.setFill()
				let line = isFlipped ? row : grid.count - 1 - row
				NSRect(x: CGFloat(column) * Self.cell, y: originY + CGFloat(line) * Self.cell,
					   width: Self.cell, height: Self.cell).fill()
			}
		}
		let text = (title as NSString).size(withAttributes: titleAttributes)
		(title as NSString).draw(at: NSPoint(x: boxSide + Self.gap, y: ((bounds.height - text.height) / 2).rounded()),
								 withAttributes: titleAttributes)
	}

	// MARK: Input

	/// Flips the state and sends the action, as a click does.
	func toggle() {
		guard isEnabled else { return }
		state = state == .on ? .off : .on
		sendAction(action, to: target)
	}

	override func performClick(_ sender: Any?) {
		toggle()
	}

	override var acceptsFirstResponder: Bool { isEnabled }

	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	override func mouseDown(with event: NSEvent) {
		guard isEnabled, let window else { return }
		var inside = true
		// The click counts only if the button comes up inside.
		while let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
			inside = bounds.contains(convert(next.locationInWindow, from: nil))
			if next.type == .leftMouseUp { break }
		}
		if inside { toggle() }
	}

	override func keyDown(with event: NSEvent) {
		if event.charactersIgnoringModifiers == " " {
			toggle()
		} else {
			super.keyDown(with: event)
		}
	}

	override var focusRingMaskBounds: NSRect {
		NSRect(x: 0, y: ((bounds.height - boxSide) / 2).rounded(.down), width: boxSide, height: boxSide)
	}

	override func drawFocusRingMask() {
		focusRingMaskBounds.fill()
	}

	// MARK: Accessibility

	override func accessibilityValue() -> Any? {
		NSNumber(value: state == .on ? 1 : 0)
	}

	override func accessibilityPerformPress() -> Bool {
		guard isEnabled else { return false }
		toggle()
		return true
	}
}

/// A borderless pop-up whose arrow is a pixel ▾ in lavender instead of the system chevrons.
final class PixelPopUpButton: NSPopUpButton {

	/// 5 x 3 font pixels, drawn 2 pt each.
	static let arrow = PixelMask(width: 5, height: 3, bits: [
		true, true, true, true, true,
		false, true, true, true, false,
		false, false, true, false, false,
	])

	/// Room on the right for the arrow.
	static let arrowSpace: CGFloat = 14

	override init(frame buttonFrame: NSRect, pullsDown flag: Bool) {
		super.init(frame: buttonFrame, pullsDown: flag)
		(cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	override var intrinsicContentSize: NSSize {
		var size = super.intrinsicContentSize
		size.width += Self.arrowSpace
		return size
	}

	override func draw(_ dirtyRect: NSRect) {
		super.draw(dirtyRect)
		let mask = Self.arrow
		let origin = NSPoint(x: (bounds.maxX - CGFloat(mask.width) * 2).rounded(.down),
							 y: ((bounds.height - CGFloat(mask.height) * 2) / 2).rounded(.down))
		mask.fill(at: origin, pointsPerPixel: 2, color: Palette.lavender, flipped: isFlipped)
	}
}
