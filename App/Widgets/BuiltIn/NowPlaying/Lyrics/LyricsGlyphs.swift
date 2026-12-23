//
//  LyricsGlyphs.swift
//  Touchbar Customizations
//
//  The lyrics button (a single note) and the small note shown beside the lines, 7 x 7 font
//  pixels at 2 pt per pixel (14 x 14 pt), drawn as `#`/`.` rows like `VolumeGlyphs`.
//

import AppKit

enum LyricsGlyphs {

	/// The Control button: one eighth note.
	static let button = [
		"...##..",
		"...#.#.",
		"...#..#",
		"...#...",
		".###...",
		"####...",
		".##...."
	]

	/// Two beamed notes, shown beside the lines while they play.
	static let note = [
		"..#####",
		"..#...#",
		"..#...#",
		"..#...#",
		"###.###",
		"###.###",
		".#...#."
	]

	/// Rendered through `NowPlayingGlyphs.image` (2 pt per pixel).
	static func image(_ rows: [String], color: NSColor) -> NSImage {
		return NowPlayingGlyphs.image(rows, color: PixelColor(color))
	}

}

extension PixelColor {

	/// The nearest opaque sRGB colour (alpha is dropped).
	init(_ color: NSColor) {
		let c = color.usingColorSpace(.sRGB) ?? color
		func byte(_ v: CGFloat) -> UInt32 { UInt32((min(1, max(0, v)) * 255).rounded()) }
		self.init(rgb: byte(c.redComponent) << 16 | byte(c.greenComponent) << 8 | byte(c.blueComponent))
	}

}
