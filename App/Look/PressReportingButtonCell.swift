//
//  PressReportingButtonCell.swift
//  Touchbar Customizations
//
//  On the Touch Bar, AppKit tracks a button's touch on its cell: touch-down, drag off or
//  back on, lift and cancel each call only `cell.highlight(_:withFrame:in:)`, never the
//  button's `isHighlighted` setter. A button that draws its own pressed look (a dimmed
//  icon, a recoloured glyph) uses this cell and redraws in `onPressChange`, so the look
//  follows the touch and the screen-edge mouse path (which sets `isHighlighted`) alike.
//

import AppKit

final class PressReportingButtonCell: NSButtonCell {

	/// Called on the main thread with the cell's highlight after every change.
	var onPressChange: ((Bool) -> Void)?

	override var isHighlighted: Bool {
		didSet { onPressChange?(isHighlighted) }
	}

	override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) {
		super.highlight(flag, withFrame: cellFrame, in: controlView)
		onPressChange?(isHighlighted)
	}

}
