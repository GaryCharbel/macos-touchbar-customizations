//
//  ClockCells.swift
//  Touchbar Customizations
//
//  Silkscreen's digits are not monospaced (bold `1` advances 6 font pixels, the
//  others 7), so the clock lays each character in a fixed cell: a `1` coming or
//  going never moves the colon or resizes the item.
//

import AppKit

enum ClockCells {

	/// Cell widths in font pixels (bold advances: digits 7, colon 4).
	static let digitCell = 7
	static let colonCell = 4
	/// `1` is one font pixel narrower than the other digits. Shifting it right by one
	/// lines its right edge up with theirs, so the gap before a colon or the next digit stays the same.
	static let oneOffset = 1
	/// `HH:MM` and `:SS`, minus the last cell's trailing blank column.
	static let mainWidth = 4 * digitCell + colonCell - 1
	static let secondsWidth = 2 * digitCell + colonCell - 1

	static let mainPointsPerPixel = 3
	static let secondsPointsPerPixel = 2

	/// Hours always take two cells, right-aligned (`8:28` leaves the first cell blank).
	static func mainMask(_ main: String) -> PixelMask {
		let halves = main.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
		let hours = fit(halves.first.map(Array.init) ?? [], cells: 2)
		let minutes = fit(halves.count > 1 ? Array(halves[1]) : [], cells: 2)
		return compose(hours + [":"] + minutes, width: mainWidth)
	}

	/// `:SS`, colon included.
	static func secondsMask(_ seconds: String) -> PixelMask {
		let digits = fit(Array(seconds.drop { $0 == ":" }), cells: 2)
		return compose([":"] + digits, width: secondsWidth)
	}

	/// Main: bold, 3 pt per font pixel, near-white. Always 93 x 15 pt.
	static func mainImage(_ main: String) -> NSImage {
		return PixelText.image(mainMask(main), pointsPerPixel: mainPointsPerPixel, color: Palette.nearWhite)
	}

	/// Seconds: bold, 2 pt per font pixel, red (they change every second). Always 34 x 10 pt.
	static func secondsImage(_ seconds: String) -> NSImage {
		return PixelText.image(secondsMask(seconds), pointsPerPixel: secondsPointsPerPixel, color: Palette.red)
	}

	// MARK: Date

	/// English capitals whatever the locale, indexed by `Calendar.component(.weekday)` - 1.
	private static let weekdays = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]

	/// `MON 21`: the weekday and the day of the month, no leading zero.
	static func dateText(_ date: Date, calendar: Calendar) -> String {
		let weekday = calendar.component(.weekday, from: date)
		return "\(weekdays[(weekday - 1 + 7) % 7]) \(calendar.component(.day, from: date))"
	}

	/// The date: regular, 1 pt per font pixel, lavender. At most 38 x 5 pt.
	static func dateImage(_ text: String) -> NSImage {
		return PixelText.image(text, font: .regular, pointsPerPixel: 1, color: Palette.lavender)
	}

	// MARK: Composition

	/// The last `cells` characters, padded on the left with blanks.
	private static func fit(_ chars: [Character], cells: Int) -> [Character?] {
		let tail = chars.suffix(cells).map { Optional($0) }
		return Array(repeating: nil, count: cells - tail.count) + tail
	}

	private static func compose(_ cells: [Character?], width: Int) -> PixelMask {
		let rows = PixelText.rows
		var bits = [Bool](repeating: false, count: width * rows)
		var x = 0
		for cell in cells {
			let cellWidth = cell == ":" ? colonCell : digitCell
			if let char = cell {
				let glyph = mask(for: char)
				let offset = char == "1" ? oneOffset : 0
				// Clip to the cell and the image: a glyph never spills into its neighbour.
				let limit = min(glyph.width, cellWidth - offset, width - x - offset)
				for y in 0..<min(rows, glyph.height) {
					for gx in 0..<max(0, limit) where glyph.bits[y * glyph.width + gx] {
						bits[y * width + x + offset + gx] = true
					}
				}
			}
			x += cellWidth
		}
		return PixelMask(width: width, height: rows, bits: bits)
	}

	/// Per-character bold masks, made once. Main thread only.
	private static var cache: [Character: PixelMask] = [:]

	private static func mask(for char: Character) -> PixelMask {
		if let cached = cache[char] {
			return cached
		}
		let made = PixelText.mask(String(char), font: .bold)
		cache[char] = made
		return made
	}

}
