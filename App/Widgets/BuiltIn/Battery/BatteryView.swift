//
//  BatteryView.swift
//  Touchbar Customizations
//
//  Draws the pixel battery (and the bolt, and the percentage). No boxes, no
//  background. Red is for low and critical, and for the bolt while charging.
//

import AppKit

final class BatteryView: NSView {

	/// The glyph bottom, as on the Volume and Now Playing glyphs.
	static let glyphBottom: CGFloat = 8
	static let textGap: CGFloat = 4
	static let iconWidth: CGFloat = 24

	/// The icon alone, or the icon with the percentage after it. The width is constant across
	/// digits: it is measured against "100%", the widest text.
	static func width(showsPercent: Bool) -> CGFloat {
		guard showsPercent else { return iconWidth }
		return iconWidth + textGap + CGFloat(PixelText.width("100%", font: .regular, pointsPerPixel: BatteryGlyphs.pointsPerPixel))
	}

	private(set) var state = BatteryState.none
	private(set) var look = BatteryLook.make(.none, reduceMotion: true)
	private(set) var showsPercent = false
	private(set) var blinkOn = true

	override var isFlipped: Bool { false }

	/// The widget's container is the one accessibility element (label and value); the
	/// drawing under it is not announced a second time.
	override init(frame frameRect: NSRect) {
		super.init(frame: frameRect)
		setAccessibilityElement(false)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	func update(state: BatteryState, look: BatteryLook, showsPercent: Bool, blinkOn: Bool) {
		guard state != self.state || look != self.look || showsPercent != self.showsPercent || blinkOn != self.blinkOn else {
			return
		}
		self.state = state
		self.look = look
		self.showsPercent = showsPercent
		self.blinkOn = blinkOn
		needsDisplay = true
	}

	var bodyColor: PixelColor {
		look.tone == .normal ? Palette.lavender : Palette.red
	}

	var boltColor: PixelColor? {
		switch look.bolt {
		case .none: return nil
		case .charging: return Palette.red
		case .plugged: return Palette.lavender
		}
	}

	override func draw(_ dirtyRect: NSRect) {
		guard state.hasBattery, blinkOn else { return }
		NSGraphicsContext.current?.imageInterpolation = .none
		let ppp = CGFloat(BatteryGlyphs.pointsPerPixel)
		let batteryRows = BatteryGlyphs.battery(percent: state.percent)
		let boltWidth = CGFloat(BatteryGlyphs.bolt[0].count) * ppp
		let batteryX = boltWidth + CGFloat(BatteryGlyphs.boltGap) * ppp
		let batteryHeight = CGFloat(batteryRows.count) * ppp

		if let color = boltColor {
			let image = NowPlayingGlyphs.image(BatteryGlyphs.bolt, color: color)
			let y = Self.glyphBottom + ppp   // centred on the battery's interior rows
			image.draw(at: NSPoint(x: 0, y: y), from: .zero, operation: .sourceOver, fraction: 1)
		}
		let battery = NowPlayingGlyphs.image(batteryRows, color: bodyColor)
		battery.draw(at: NSPoint(x: batteryX, y: Self.glyphBottom), from: .zero, operation: .sourceOver, fraction: 1)

		if showsPercent {
			let text = PixelText.image("\(state.percent)%", font: .regular, pointsPerPixel: BatteryGlyphs.pointsPerPixel, color: bodyColor)
			let y = Self.glyphBottom + ((batteryHeight - text.size.height) / 2).rounded(.down)
			text.draw(at: NSPoint(x: Self.iconWidth + Self.textGap, y: y), from: .zero, operation: .sourceOver, fraction: 1)
		}
	}
}
