//
//  LauncherButton.swift
//  Touchbar Customizations
//
//  One app on the Launcher: the app icon, cropped to its artwork, at 28x28 pt, no bezel,
//  and a 2x2 pt red dot right under it, on the bar's bottom edge, while the app is running.
//

import AppKit

final class LauncherButton: NSButton {

	static let iconSide: CGFloat = 28
	static let dotSide: CGFloat = 2
	static let height: CGFloat = 30

	let app: LauncherApp
	let iconView = NSImageView()
	let runningDot = NSView()

	var isRunning: Bool = false {
		didSet { runningDot.isHidden = isRunning == false }
	}

	init(app: LauncherApp, icon: NSImage) {
		self.app = app
		super.init(frame: NSRect(x: 0, y: 0, width: LauncherButton.iconSide, height: LauncherButton.height))
		title = ""
		image = nil
		isBordered = false
		bezelStyle = .regularSquare
		setButtonType(.momentaryChange)
		setAccessibilityLabel(app.name)
		(cell as? PressReportingButtonCell)?.onPressChange = { [weak self] pressed in
			self?.iconView.alphaValue = pressed ? 0.6 : 1
		}

		let side = LauncherButton.iconSide, dot = LauncherButton.dotSide
		// The icon fills the top 28 pt of the 30 pt bar; the dot takes the 2 pt under it.
		iconView.frame = NSRect(x: 0, y: dot, width: side, height: side)
		iconView.imageScaling = .scaleProportionallyUpOrDown
		iconView.image = icon
		iconView.setAccessibilityElement(false)
		addSubview(iconView)

		runningDot.frame = NSRect(x: (side - dot) / 2, y: 0, width: dot, height: dot)
		runningDot.wantsLayer = true
		runningDot.layer?.backgroundColor = Palette.red.cgColor
		runningDot.isHidden = true
		addSubview(runningDot)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override var isFlipped: Bool {
		return false
	}

	override var intrinsicContentSize: NSSize {
		return NSSize(width: LauncherButton.iconSide, height: LauncherButton.height)
	}

	/// The icon dims while pressed (touch or screen-edge mouse); see `PressReportingButtonCell`.
	override class var cellClass: AnyClass? {
		get { PressReportingButtonCell.self }
		set { /* fixed: the dim needs the reporting cell */ }
	}

	/// The icon and dot never take the click: the whole button does.
	override func hitTest(_ point: NSPoint) -> NSView? {
		guard isHidden == false, frame.contains(point) else {
			return nil
		}
		return self
	}

}
