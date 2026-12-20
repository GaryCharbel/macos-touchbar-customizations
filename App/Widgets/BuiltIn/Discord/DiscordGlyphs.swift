//
//  DiscordGlyphs.swift
//  Touchbar Customizations
//
//  The Discord widget's pixel art (plan 3 Task 4, approved by Gary 2026-12-19 with the
//  wider mic). `#` is one art pixel = 2 pt. Original art; no Discord logo is drawn.
//  A glyph is drawn as layers, each one colour, nearest-neighbour only.
//

import AppKit

enum DiscordGlyphs {

	/// 9 x 7, the wider mic: 18 x 14 pt.
	static let mic = [
		"..#####..",
		"..#####..",
		"..#####..",
		"#.#####.#",
		".#######.",
		"....#....",
		"...###..."
	]

	/// 7 x 7: 14 x 14 pt.
	static let headphones = [
		"..###..",
		".#...#.",
		"#.....#",
		"#.....#",
		"##...##",
		"##...##",
		"##...##"
	]

	/// 3 x 5 badge digits and the `+` of `9+`.
	static let digits: [Character: [String]] = [
		"1": [".#.", "##.", ".#.", ".#.", "###"],
		"2": ["###", "..#", "###", "#..", "###"],
		"3": ["###", "..#", "###", "..#", "###"],
		"4": ["#.#", "#.#", "###", "..#", "..#"],
		"5": ["###", "#..", "###", "..#", "###"],
		"6": ["###", "#..", "###", "#.#", "###"],
		"7": ["###", "..#", ".#.", ".#.", ".#."],
		"8": ["###", "#.#", "###", "#.#", "###"],
		"9": ["###", "#.#", "###", "..#", "###"],
		"+": ["...", ".#.", "###", ".#.", "..."]
	]

	/// The unread dot's core, 2 x 2 px; with its ring 4 x 4 px (8 x 8 pt).
	static let badgeDotCore = ["##", "##"]

	/// The mic's 2 px slash: its left edge in each row.
	static let micSlashLeftEdges = [7, 6, 5, 4, 3, 2, 1]

	/// One colour layer of a glyph.
	struct Layer: Equatable {
		let rows: [String]
		let color: PixelColor
	}

	// MARK: Glyphs

	static func mic(_ color: PixelColor) -> [Layer] {
		return [Layer(rows: mic, color: color)]
	}

	/// The muted mic: lavender with a 2 px near-white slash.
	static var mutedMic: [Layer] {
		var slash = Set<Cell>()
		for (row, left) in micSlashLeftEdges.enumerated() {
			slash.insert(Cell(x: left, y: row))
			slash.insert(Cell(x: left + 1, y: row))
		}
		return struck(mic, slash: slash)
	}

	static func headphones(_ color: PixelColor) -> [Layer] {
		return [Layer(rows: headphones, color: color)]
	}

	/// Deafened: lavender headphones with a 1 px near-white anti-diagonal.
	static var deafenedHeadphones: [Layer] {
		let size = headphones.count
		return struck(headphones, slash: Set((0..<size).map { Cell(x: size - 1 - $0, y: $0) }))
	}

	/// The badge: near-white fill with a 1 px `outline` ring (8-neighbour) around it. Nil
	/// text is the dot; otherwise the digits, 1 px apart.
	static func badge(text: String?) -> [Layer] {
		var fill: [String]
		if let text {
			fill = []
			for character in text {
				guard let digit = digits[character] else {
					continue
				}
				fill = fill.isEmpty ? digit : zip(fill, digit).map { $0 + "." + $1 }
			}
			if fill.isEmpty {
				fill = badgeDotCore
			}
		} else {
			fill = badgeDotCore
		}
		let padded = pad(fill)
		return [Layer(rows: ring(around: padded), color: Palette.outline),
				Layer(rows: padded, color: Palette.nearWhite)]
	}

	// MARK: Images

	/// Size in points: 2 pt per art pixel.
	static func size(of layers: [Layer]) -> NSSize {
		let width = layers.map { $0.rows.map(\.count).max() ?? 0 }.max() ?? 0
		let height = layers.map(\.rows.count).max() ?? 0
		return NSSize(width: CGFloat(width * NowPlayingGlyphs.pointsPerPixel),
					  height: CGFloat(height * NowPlayingGlyphs.pointsPerPixel))
	}

	/// The layers in one 2x bitmap, written once, later layers over earlier ones; each
	/// art pixel is a block of 2 x 2 pt. The bytes are the Palette colours exactly (retagged
	/// sRGB, as `PixelText.image`), so nothing drifts when it is drawn.
	static func image(_ layers: [Layer]) -> NSImage {
		let ppp = NowPlayingGlyphs.pointsPerPixel
		let block = 2 * ppp
		let size = size(of: layers)
		let cols = Int(size.width) / ppp, rows = Int(size.height) / ppp
		let pw = cols * block, ph = rows * block
		guard pw > 0, ph > 0,
			  let raw = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
										 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
										 colorSpaceName: .calibratedRGB, bitmapFormat: [], bytesPerRow: pw * 4,
										 bitsPerPixel: 32),
			  let rep = raw.retagging(with: .sRGB),
			  let buf = rep.bitmapData else {
			return NSImage(size: size)
		}
		rep.size = size
		buf.initialize(repeating: 0, count: pw * ph * 4)
		for layer in layers {
			for (y, line) in layer.rows.enumerated() {
				for (x, char) in line.enumerated() where char == "#" {
					for py in (y * block)..<((y + 1) * block) {
						for px in (x * block)..<((x + 1) * block) {
							let o = py * pw * 4 + px * 4
							buf[o] = layer.color.red
							buf[o + 1] = layer.color.green
							buf[o + 2] = layer.color.blue
							buf[o + 3] = 255
						}
					}
				}
			}
		}
		let image = NSImage(size: size)
		image.addRepresentation(rep)
		return image
	}

	// MARK: Helpers

	private struct Cell: Hashable {
		let x: Int
		let y: Int
	}

	/// The glyph in lavender without the slash cells, and the slash in near-white.
	private static func struck(_ rows: [String], slash: Set<Cell>) -> [Layer] {
		let base = rows.enumerated().map { y, row in
			String(row.enumerated().map { x, char in slash.contains(Cell(x: x, y: y)) ? "." : char })
		}
		let width = rows.map(\.count).max() ?? 0
		let strike = (0..<rows.count).map { y in
			String((0..<width).map { x in slash.contains(Cell(x: x, y: y)) ? "#" : "." })
		}
		return [Layer(rows: base, color: Palette.lavender), Layer(rows: strike, color: Palette.nearWhite)]
	}

	/// One empty pixel on every side, room for the ring.
	private static func pad(_ rows: [String]) -> [String] {
		let width = (rows.map(\.count).max() ?? 0) + 2
		let empty = String(repeating: ".", count: width)
		return [empty] + rows.map { "." + $0.padding(toLength: width - 2, withPad: ".", startingAt: 0) + "." } + [empty]
	}

	/// Every empty cell touching a filled one, including diagonally.
	private static func ring(around rows: [String]) -> [String] {
		let grid = rows.map { Array($0).map { $0 == "#" } }
		let height = grid.count
		let width = grid.first?.count ?? 0
		return (0..<height).map { y in
			String((0..<width).map { x -> Character in
				guard !grid[y][x] else {
					return "."
				}
				for dy in -1...1 {
					for dx in -1...1 {
						let nx = x + dx, ny = y + dy
						if nx >= 0, nx < width, ny >= 0, ny < height, grid[ny][nx] {
							return "#"
						}
					}
				}
				return "."
			})
		}
	}

}
