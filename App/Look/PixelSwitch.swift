//
//  PixelSwitch.swift
//  Touchbar Customizations
//
//  An on/off switch drawn from pixel grids: 14 x 6 cells of 2 pt (28 x 12 pt), stepped
//  corners, no border. The knob's side says the value, its width says pressed and a
//  checkerboard says disabled, so nothing rests on colour alone. For VoiceOver it is a
//  checkbox with the switch subrole; its value is 1 or 0.
//

import AppKit

final class PixelSwitch: NSControl {

	/// The art, cell by cell: T track, K knob, k knob alternate (disabled checker), . empty.
	enum Grids {
		static let on = [
			".TTTTTTTTTTTT.",
			"TTTTTTTTTKKKKT",
			"TTTTTTTTTKKKKT",
			"TTTTTTTTTKKKKT",
			"TTTTTTTTTKKKKT",
			".TTTTTTTTTTTT.",
		]
		static let off = [
			".TTTTTTTTTTTT.",
			"TKKKKTTTTTTTTT",
			"TKKKKTTTTTTTTT",
			"TKKKKTTTTTTTTT",
			"TKKKKTTTTTTTTT",
			".TTTTTTTTTTTT.",
		]
		static let onPressed = [
			".TTTTTTTTTTTT.",
			"TTTTTTTKKKKKKT",
			"TTTTTTTKKKKKKT",
			"TTTTTTTKKKKKKT",
			"TTTTTTTKKKKKKT",
			".TTTTTTTTTTTT.",
		]
		static let offPressed = [
			".TTTTTTTTTTTT.",
			"TKKKKKKTTTTTTT",
			"TKKKKKKTTTTTTT",
			"TKKKKKKTTTTTTT",
			"TKKKKKKTTTTTTT",
			".TTTTTTTTTTTT.",
		]
		static let onDisabled = [
			".TTTTTTTTTTTT.",
			"TTTTTTTTTKkKkT",
			"TTTTTTTTTkKkKT",
			"TTTTTTTTTKkKkT",
			"TTTTTTTTTkKkKT",
			".TTTTTTTTTTTT.",
		]
		static let offDisabled = [
			".TTTTTTTTTTTT.",
			"TKkKkTTTTTTTTT",
			"TkKkKTTTTTTTTT",
			"TKkKkTTTTTTTTT",
			"TkKkKTTTTTTTTT",
			".TTTTTTTTTTTT.",
		]
	}

	/// Points per grid cell.
	static let cell: CGFloat = 2

	var isOn = false {
		didSet {
			guard isOn != oldValue else { return }
			needsDisplay = true
			NSAccessibility.post(element: self, notification: .valueChanged)
		}
	}

	private var isPressed = false {
		didSet { needsDisplay = true }
	}

	override var isEnabled: Bool {
		didSet { needsDisplay = true }
	}

	override init(frame frameRect: NSRect) {
		super.init(frame: frameRect)
		setAccessibilityElement(true)
		setAccessibilityRole(.checkBox)
		setAccessibilitySubrole(.switch)
	}

	convenience init() {
		self.init(frame: NSRect(origin: .zero, size: NSSize(width: 28, height: 12)))
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	override var intrinsicContentSize: NSSize {
		NSSize(width: CGFloat(Grids.on[0].count) * Self.cell, height: CGFloat(Grids.on.count) * Self.cell)
	}

	/// The grid for the current value, press and enabled state.
	var currentGrid: [String] {
		switch (isOn, isEnabled, isPressed) {
		case (true, false, _): return Grids.onDisabled
		case (false, false, _): return Grids.offDisabled
		case (true, true, true): return Grids.onPressed
		case (false, true, true): return Grids.offPressed
		case (true, true, false): return Grids.on
		case (false, true, false): return Grids.off
		}
	}

	private func color(for cell: Character) -> PixelColor? {
		switch cell {
		case "T": return isOn && isEnabled ? Palette.hood : Palette.hoodShade
		case "K":
			if !isEnabled { return Palette.faceShade }
			if isPressed { return Palette.lavender }
			return isOn ? Palette.nearWhite : Palette.faceShade
		case "k": return Palette.hoodShade
		default: return nil
		}
	}

	override func draw(_ dirtyRect: NSRect) {
		let grid = currentGrid
		let size = intrinsicContentSize
		// Centred on whole points, so each 2 pt cell is 4 device pixels exactly.
		let originX = ((bounds.width - size.width) / 2).rounded(.down)
		let originY = ((bounds.height - size.height) / 2).rounded(.down)
		for (row, line) in grid.enumerated() {
			for (column, cell) in line.enumerated() {
				guard let color = color(for: cell) else { continue }
				color.nsColor.setFill()
				NSRect(x: originX + CGFloat(column) * Self.cell,
					   y: originY + CGFloat(isFlipped ? row : grid.count - 1 - row) * Self.cell,
					   width: Self.cell, height: Self.cell).fill()
			}
		}
	}

	// MARK: Input

	/// Flips the value and sends the action, as a click does.
	func toggle() {
		guard isEnabled else { return }
		isOn.toggle()
		sendAction(action, to: target)
	}

	override var acceptsFirstResponder: Bool { isEnabled }

	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	override func mouseDown(with event: NSEvent) {
		guard isEnabled, let window else { return }
		isPressed = true
		var inside = true
		// Track until the button comes up; the press only counts if it ends inside.
		while let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
			inside = bounds.contains(convert(next.locationInWindow, from: nil))
			isPressed = inside
			if next.type == .leftMouseUp { break }
		}
		isPressed = false
		if inside { toggle() }
	}

	override func keyDown(with event: NSEvent) {
		if event.charactersIgnoringModifiers == " " {
			toggle()
		} else {
			super.keyDown(with: event)
		}
	}

	override var focusRingMaskBounds: NSRect { bounds }

	override func drawFocusRingMask() {
		bounds.fill()
	}

	// MARK: Accessibility

	override func accessibilityValue() -> Any? {
		NSNumber(value: isOn ? 1 : 0)
	}

	override func accessibilityPerformPress() -> Bool {
		guard isEnabled else { return false }
		toggle()
		return true
	}
}
