//
//  ClockCellsTests.swift
//  AppTests
//
//  Silkscreen's `1` is narrower than the other digits: fixed cells keep every
//  time the same size, with the colon in the same column.
//

import XCTest
@testable import TouchbarCustomizations

final class ClockCellsTests: XCTestCase {

	/// Every main string the clock can show, in 24- and 12-hour time.
	private var allMains: [String] {
		var out: [String] = []
		for hour in 0..<24 {
			for minute in 0..<60 {
				let h12 = hour % 12 == 0 ? 12 : hour % 12
				out.append(String(format: "%02d:%02d", hour, minute))
				out.append(String(format: "%d:%02d", h12, minute))
			}
		}
		return out
	}

	private func column(_ mask: PixelMask, _ x: Int) -> [Bool] {
		return (0..<mask.height).map { mask.bits[$0 * mask.width + x] }
	}

	func testEverySecondOfTheDayHasOneSize() {
		// The bold colon's ink columns (two wide, after a blank column).
		let colon = PixelText.mask(":", font: .bold)
		let colonInk = (0..<colon.width).filter { x in self.column(colon, x).contains(true) }
		XCTAssertFalse(colonInk.isEmpty)
		// The main colon is in the third cell, after two digit cells.
		let mainColon = colonInk.map { 2 * ClockCells.digitCell + $0 }

		for main in allMains {
			let mask = ClockCells.mainMask(main)
			XCTAssertEqual(mask.width, ClockCells.mainWidth, main)
			XCTAssertEqual(mask.height, PixelText.rows, main)
			for (x, inkX) in zip(mainColon, colonInk) {
				XCTAssertEqual(column(mask, x), column(colon, inkX), "\(main): colon moved")
			}
			XCTAssertFalse(column(mask, mainColon[0] - 1).contains(true), main)
			XCTAssertFalse(column(mask, mainColon[mainColon.count - 1] + 1).contains(true), main)
		}
		for second in 0..<60 {
			let text = String(format: ":%02d", second)
			let mask = ClockCells.secondsMask(text)
			XCTAssertEqual(mask.width, ClockCells.secondsWidth, text)
			for x in colonInk {
				XCTAssertEqual(column(mask, x), column(colon, x), text)
			}
		}
	}

	/// Every digit keeps all its ink inside its cell, in every position of both fields.
	func testEveryDigitSurvivesTheCellClip() {
		let mainCells = [0, 7, 18, 25]
		let secondsCells = [4, 11]
		for digit in "0123456789" {
			let glyph = PixelText.mask(String(digit), font: .bold)
			let ink = (0..<glyph.width).filter { x in self.column(glyph, x).contains(true) }
			XCTAssertFalse(ink.isEmpty, String(digit))
			let offset = digit == "1" ? ClockCells.oneOffset : 0
			let d = String(digit)
			for (mask, cells) in [(ClockCells.mainMask(d + d + ":" + d + d), mainCells),
								  (ClockCells.secondsMask(":" + d + d), secondsCells)] {
				for origin in cells {
					for x in ink {
						XCTAssertEqual(column(mask, origin + offset + x), column(glyph, x), "\(digit) at \(origin)")
					}
				}
			}
		}
	}

	func testWidthsInPoints() {
		XCTAssertEqual(ClockCells.mainWidth, 31)
		XCTAssertEqual(ClockCells.secondsWidth, 17)
		let main = ClockCells.mainImage("11:11")
		let seconds = ClockCells.secondsImage(":11")
		XCTAssertEqual(main.size, NSSize(width: 93, height: 15))
		XCTAssertEqual(seconds.size, NSSize(width: 34, height: 10))
		XCTAssertEqual(ClockCells.mainImage("20:28").size, main.size)
		XCTAssertEqual(ClockCells.secondsImage(":02").size, seconds.size)
		// 2x bitmap: each font pixel is a whole block of device pixels.
		XCTAssertEqual(main.representations.first?.pixelsWide, 186)
		XCTAssertEqual(seconds.representations.first?.pixelsWide, 68)
	}

	/// 12-hour time leaves the first hour cell blank: the hours are right-aligned.
	func testTwelveHourLeavesTheFirstCellBlank() {
		let mask = ClockCells.mainMask("8:28")
		for x in 0..<ClockCells.digitCell {
			XCTAssertFalse(column(mask, x).contains(true), "column \(x)")
		}
		let padded = ClockCells.mainMask("08:28")
		let eight = ClockCells.digitCell..<mask.width
		for x in eight {
			XCTAssertEqual(column(mask, x), column(padded, x), "column \(x)")
		}
	}

	func testColours() {
		let main = ClockCells.mainImage("20:28")
		let seconds = ClockCells.secondsImage(":02")
		XCTAssertEqual(firstOpaque(main), Palette.nearWhite)
		XCTAssertEqual(firstOpaque(seconds), Palette.red)
	}

	private func firstOpaque(_ image: NSImage) -> PixelColor? {
		guard let rep = image.representations.first as? NSBitmapImageRep, let data = rep.bitmapData else {
			return nil
		}
		for i in stride(from: 0, to: rep.pixelsWide * rep.pixelsHigh * 4, by: 4) where data[i + 3] == 255 {
			return PixelColor(rgb: UInt32(data[i]) << 16 | UInt32(data[i + 1]) << 8 | UInt32(data[i + 2]))
		}
		return nil
	}

	// MARK: Date

	private func day(_ y: Int, _ m: Int, _ d: Int, locale: String = "en_US") -> (Date, Calendar) {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC")!
		calendar.locale = Locale(identifier: locale)
		return (calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!, calendar)
	}

	func testDateText() {
		for (y, m, d, expected) in [(2026, 12, 21, "MON 21"), (2026, 12, 1, "TUE 1"), (2027, 1, 3, "SUN 3")] {
			for locale in ["en_US", "fr_FR"] {
				let (date, calendar) = day(y, m, d, locale: locale)
				XCTAssertEqual(ClockCells.dateText(date, calendar: calendar), expected, locale)
			}
		}
	}

	func testEveryDateTextHasGlyphs() {
		// Every weekday and every day number draws pixels in every letter and digit.
		for name in ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"] {
			for ch in name + "0123456789 " where ch != " " {
				XCTAssertTrue(PixelText.mask(String(ch), font: .regular).bits.contains(true), "no glyph for \(ch)")
			}
		}
	}

	func testDateImageFitsAboveSeconds() {
		for text in ["MON 21", "WED 30", "THU 31", "SAT 28", "TUE 1"] {
			let image = ClockCells.dateImage(text)
			XCTAssertLessThanOrEqual(image.size.width, 38, text)
			XCTAssertLessThanOrEqual(image.size.height, 10, text)
			XCTAssertGreaterThan(image.size.width, 0, text)
		}
	}
}
