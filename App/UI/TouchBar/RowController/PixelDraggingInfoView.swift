//
//  PixelDraggingInfoView.swift
//  Touchbar Customizations
//
//  The file name that follows a file dragged onto the row (with cursor support on), in
//  Silkscreen 8 pt near-white, drawn without antialiasing by `PKScrollingLabel`. No filled
//  pill behind it: the look has no boxes.
//

import AppKit
import PockKit

final class PixelDraggingInfoView: PKDraggingInfoView {

	/// Longest name shown before it scrolls.
	static let maxLabelWidth: CGFloat = 200

	override func setupNameLabel(for filepath: URL) -> NSView {
		let container = NSView(frame: .zero)
		let nameLabel = PKScrollingLabel()
		nameLabel.font = PixelFont.regular.nsFont(size: 8)
		nameLabel.textColor = Palette.nearWhite.nsColor
		nameLabel.text = filepath.lastPathComponent
		let width = min(Self.maxLabelWidth, ceil(nameLabel.stringSize.width))
		nameLabel.frame = NSRect(x: 4, y: 0, width: width, height: 15)
		nameLabel.speed = nameLabel.stringSize.width > Self.maxLabelWidth ? 20 : 0
		container.addSubview(nameLabel)
		container.frame = NSRect(x: 20, y: 0, width: width + 8, height: 15)
		addSubview(container)
		return container
	}
}

extension RowTouchBarController {

	/// The dragged-file label in the look.
	static func makeLookDraggingInfoView(filepath: URL) -> PKDraggingInfoView {
		return PixelDraggingInfoView(filepath: filepath)
	}
}
