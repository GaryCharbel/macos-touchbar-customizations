//
//  PixelTabButton.swift
//  Touchbar Customizations
//
//  A tab label drawn as pixel text, so its frame is the ink of the label exactly and the
//  underline can start on the label's first pixel. Active: bold near-white. Inactive:
//  regular dim lavender. No box. VoiceOver reads it as a tab with its selected state.
//

import AppKit

final class PixelTabButton: NSButton {

	/// Points per font pixel: 16 pt Silkscreen.
	static let pointsPerPixel = 2

	var isActive = false {
		didSet {
			guard isActive != oldValue else { return }
			render()
			NSAccessibility.post(element: self, notification: .valueChanged)
		}
	}

	var labelFont: PixelFont { isActive ? .bold : .regular }
	var labelColor: PixelColor { isActive ? Palette.nearWhite : Palette.faceShade }

	init(title: String, target: AnyObject?, action: Selector?) {
		super.init(frame: .zero)
		self.title = title
		self.target = target
		self.action = action
		isBordered = false
		bezelStyle = .regularSquare
		setButtonType(.momentaryChange)
		imagePosition = .imageOnly
		imageScaling = .scaleNone
		setAccessibilityRole(.radioButton)
		setAccessibilitySubrole(NSAccessibility.Subrole(rawValue: "AXTabButton"))
		setAccessibilityLabel(title)
		render()
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	private func render() {
		let image = PixelText.image(title, font: labelFont, pointsPerPixel: Self.pointsPerPixel, color: labelColor)
		self.image = image
		self.alternateImage = image
		// The image is the label. The title stays for VoiceOver, in Silkscreen like every
		// other title, but clear: AppKit would otherwise draw it over the pixel image.
		attributedTitle = NSAttributedString(string: title, attributes: [
			.font: labelFont.nsFont(size: 16), .foregroundColor: NSColor.clear,
		])
		setFrameSize(image.size)
		invalidateIntrinsicContentSize()
	}

	override var intrinsicContentSize: NSSize {
		image?.size ?? super.intrinsicContentSize
	}

	override func accessibilityValue() -> Any? {
		NSNumber(value: isActive ? 1 : 0)
	}

	override func isAccessibilitySelected() -> Bool {
		isActive
	}
}
