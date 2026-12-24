//
//  NowPlayingGlyphs.swift
//  Touchbar Customizations
//
//  The Now Playing controls, 9 x 9 font pixels drawn at 2 pt per pixel (18 x 18 pt), and the
//  muted speaker, 7 x 7 (14 x 14 pt). Silkscreen has no triangles, so they are drawn here.
//

import AppKit

enum NowPlayingGlyphs {

	static let pointsPerPixel = 2
	/// The muted speaker's (and the ♪'s) side in points.
	static let side: CGFloat = 14

	static let previous = [
		"##......#",
		"##.....##",
		"##....###",
		"##...####",
		"##..#####",
		"##...####",
		"##....###",
		"##.....##",
		"##......#"
	]
	static let next = [
		"#......##",
		"##.....##",
		"###....##",
		"####...##",
		"#####..##",
		"####...##",
		"###....##",
		"##.....##",
		"#......##"
	]
	static let play = [
		"##.......",
		"####.....",
		"######...",
		"########.",
		"#########",
		"########.",
		"######...",
		"####.....",
		"##......."
	]
	static let pause = [String](repeating: "###...###", count: 9)
	/// A speaker with a cross: the system output is muted.
	static let mute = [
		"...#...",
		"..##...",
		"###.#.#",
		"###..#.",
		"###.#.#",
		"..##...",
		"...#..."
	]

	/// `#` is a pixel, anything else is empty.
	static func mask(_ rows: [String]) -> PixelMask {
		let width = rows.map(\.count).max() ?? 0
		var bits: [Bool] = []
		for row in rows {
			let chars = Array(row)
			for x in 0..<width {
				bits.append(x < chars.count && chars[x] == "#")
			}
		}
		return PixelMask(width: width, height: rows.count, bits: bits)
	}

	static func image(_ rows: [String], color: PixelColor) -> NSImage {
		return PixelText.image(mask(rows), pointsPerPixel: pointsPerPixel, color: color)
	}

}
