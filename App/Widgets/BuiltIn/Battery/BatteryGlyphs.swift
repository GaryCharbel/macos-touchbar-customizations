//
//  BatteryGlyphs.swift
//  Touchbar Customizations
//
//  The pixel battery: 8 x 7 font pixels at 2 pt per pixel (16 x 14 pt) with a nub,
//  a 5 x 5 interior that fills from the left, and a 3 x 5 bolt. The bolt, one pixel
//  of gap and the battery are 12 pixels, 24 pt: the Control Strip width. The cell
//  never changes size with the level.
//

import Foundation

enum BatteryGlyphs {

	static let pointsPerPixel = 2

	/// The inside of the battery, where the fill grows.
	static let interiorWidth = 5
	static let interiorHeight = 5
	/// Empty pixel columns between the bolt and the battery.
	static let boltGap = 1

	static let bolt = [
		"..#",
		".#.",
		"###",
		".#.",
		"#.."
	]

	/// The battery at `percent` (clamped to 0...100). 0 % has no fill; any more has at
	/// least one column.
	static func battery(percent: Int) -> [String] {
		let p = min(100, max(0, percent))
		let columns = p == 0 ? 0 : max(1, (p * interiorWidth + 50) / 100)
		let fill = String(repeating: "#", count: columns) + String(repeating: ".", count: interiorWidth - columns)
		// Outline, interior that fills from the left, and a nub (the two right-most pixels
		// of the three middle rows).
		let edge = "#######."
		let plain = "#" + fill + "#."
		let nubbed = "#" + fill + "##"
		let rows = [edge, plain, nubbed, nubbed, nubbed, plain, edge]
		return rows
	}
}
