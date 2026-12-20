//
//  SelectionMarker.swift
//  Touchbar Customizations
//
//  The ▸ selected-row arrow. Silkscreen has no triangle, so it is a pixel mask: 3 x 5
//  font pixels, the cap height of the text it marks. Selection is shown by the arrow and
//  near-white text, never by colour alone and never by a box.
//

import AppKit

extension PixelMask {
	/// The ▸ selected-row arrow.
	static let selectionMarker = PixelMask(width: 3, height: 5, bits: [
		true, false, false,
		true, true, false,
		true, true, true,
		true, true, false,
		true, false, false,
	])

	/// Fills the mask's on-pixels as `pointsPerPixel` squares, top row on top, with
	/// `origin` at the mask's lowest-y corner. Pass `flipped` for a flipped view (y down).
	/// Whole points only, so edges stay crisp.
	func fill(at origin: NSPoint, pointsPerPixel: CGFloat, color: PixelColor, flipped: Bool = false) {
		color.nsColor.setFill()
		for row in 0..<height {
			for column in 0..<width where bits[row * width + column] {
				NSRect(x: origin.x + CGFloat(column) * pointsPerPixel,
					   y: origin.y + CGFloat(flipped ? row : height - 1 - row) * pointsPerPixel,
					   width: pointsPerPixel, height: pointsPerPixel).fill()
			}
		}
	}
}

/// The ▸ arrow before a selected row. 2 pt per font pixel beside 16 pt text (6 x 10 pt),
/// 1 pt beside 8 pt text. Hide it on unselected rows.
final class SelectionMarkerView: NSView {

	let pointsPerPixel: Int

	init(pointsPerPixel: Int = 2) {
		self.pointsPerPixel = pointsPerPixel
		let mask = PixelMask.selectionMarker
		super.init(frame: NSRect(x: 0, y: 0, width: mask.width * pointsPerPixel, height: mask.height * pointsPerPixel))
		setAccessibilityElement(false)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	override var intrinsicContentSize: NSSize {
		let mask = PixelMask.selectionMarker
		return NSSize(width: mask.width * pointsPerPixel, height: mask.height * pointsPerPixel)
	}

	override func draw(_ dirtyRect: NSRect) {
		PixelMask.selectionMarker.fill(at: .zero, pointsPerPixel: CGFloat(pointsPerPixel), color: Palette.nearWhite, flipped: isFlipped)
	}
}

/// A solid rectangle in one palette colour (the active tab's underline). A filled shape, not
/// a stroked line, so its edges fall on whole points.
final class PixelFillView: NSView {

	var fillColor: PixelColor {
		didSet { needsDisplay = true }
	}

	init(color: PixelColor) {
		fillColor = color
		super.init(frame: .zero)
		setAccessibilityElement(false)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	override func draw(_ dirtyRect: NSRect) {
		fillColor.nsColor.setFill()
		bounds.fill()
	}
}
