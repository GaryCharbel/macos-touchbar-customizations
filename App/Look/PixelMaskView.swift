//
//  PixelMaskView.swift
//  Touchbar Customizations
//
//  A one-colour pixel glyph drawn from a `PixelMask` at whole points per pixel, plus
//  the small window glyphs that Silkscreen lacks (the filter magnifier, the clear cross).
//

import AppKit

extension PixelMask {
	/// `#` is a pixel, anything else is empty; rows of equal length.
	init(rows: [String]) {
		let width = rows.map(\.count).max() ?? 0
		var bits: [Bool] = []
		for row in rows {
			let chars = Array(row)
			for x in 0..<width {
				bits.append(x < chars.count && chars[x] == "#")
			}
		}
		self.init(width: width, height: rows.count, bits: bits)
	}

	/// The debug console's filter glyph: a magnifier, 7 x 7.
	static let magnifier = PixelMask(rows: [
		"..###..",
		".#...#.",
		"#.....#",
		"#.....#",
		"#.....#",
		".#...#.",
		"..###.#"
	])

	/// The clear-filter cross, 5 x 5.
	static let clearCross = PixelMask(rows: [
		"#...#",
		".#.#.",
		"..#..",
		".#.#.",
		"#...#"
	])
}

/// Draws `mask` in `color`; not an accessibility element (label the control it sits in).
final class PixelMaskView: NSView {

	let mask: PixelMask
	let pointsPerPixel: Int
	var color: PixelColor {
		didSet { needsDisplay = true }
	}

	init(mask: PixelMask, pointsPerPixel: Int = 2, color: PixelColor) {
		self.mask = mask
		self.pointsPerPixel = pointsPerPixel
		self.color = color
		super.init(frame: NSRect(x: 0, y: 0, width: mask.width * pointsPerPixel, height: mask.height * pointsPerPixel))
		setAccessibilityElement(false)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	override var intrinsicContentSize: NSSize {
		return NSSize(width: mask.width * pointsPerPixel, height: mask.height * pointsPerPixel)
	}

	override func draw(_ dirtyRect: NSRect) {
		mask.fill(at: .zero, pointsPerPixel: CGFloat(pointsPerPixel), color: color, flipped: isFlipped)
	}
}
