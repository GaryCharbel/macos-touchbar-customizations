//
//  VolumeSteps.swift
//  Touchbar Customizations
//
//  The Volume widget's numbers: 16 steps (the system's volume-key step), the wave
//  count per level, the bar styles and the touch mapping. Pure, no AppKit state.
//

import CoreGraphics

enum VolumeSteps {

	static let count = 16

	/// The nearest of the 17 levels (0...16) for a volume of 0...1.
	static func level(for scalar: Float) -> Int {
		guard scalar.isFinite else {
			return 0
		}
		return min(count, max(0, Int((scalar * Float(count)).rounded())))
	}

	static func scalar(for level: Int) -> Float {
		return Float(min(count, max(0, level))) / Float(count)
	}

	/// 0 -> 0, 1-5 -> 1, 6-10 -> 2, 11-16 -> 3 (picks `SPK0` ... `SPK3`).
	static func waves(for level: Int) -> Int {
		switch level {
		case ...0: return 0
		case 1...5: return 1
		case 6...10: return 2
		default: return 3
		}
	}

	/// Where the bar starts in the widget: after the 22 pt glyph cell and an 8 pt gap.
	static let barStart: CGFloat = 30

	/// The level under a touch at `x` (widget coordinates); left of the bar reads 0.
	static func level(atX x: CGFloat, barWidth: CGFloat) -> Int {
		guard barWidth > 0, x.isFinite else {
			return 0
		}
		let raw = ((x - barStart) / barWidth * CGFloat(count)).rounded()
		return Int(min(CGFloat(count), max(0, raw)))
	}

}

/// How much of the widget fits on the row.
enum VolumeStyle: Equatable {
	/// Full width: 16 segments of 4 pt, 2 pt apart.
	case wide
	/// With Control Strip, when it fits: 16 segments of 2 pt, 2 pt apart.
	case narrow
	/// The speaker alone (tap to mute).
	case glyphOnly

	static let gap: CGFloat = 2

	/// One step's width; 0 without a bar.
	var segmentWidth: CGFloat {
		switch self {
		case .wide: return 4
		case .narrow: return 2
		case .glyphOnly: return 0
		}
	}

	/// 16 segments and 15 gaps: 94 or 62 pt.
	var barWidth: CGFloat {
		guard segmentWidth > 0 else {
			return 0
		}
		return CGFloat(VolumeSteps.count) * (segmentWidth + VolumeStyle.gap) - VolumeStyle.gap
	}

	/// 124, 92 or 22 pt.
	var width: CGFloat {
		guard barWidth > 0 else {
			return VolumeGlyphs.cellWidth
		}
		return VolumeSteps.barStart + barWidth
	}
}
