//
//  LyricsDrawingTests.swift
//  Touchbar Customizations
//

import AppKit
import XCTest
@testable import TouchbarCustomizations

final class LyricsDrawingTests: XCTestCase {

	private let white = Palette.nearWhite.nsColor

	func testShortLineUsesLargePixelText() {
		let (image, needsScroll) = LyricsDrawing.lineImage("hello", color: white, maxWidth: 800)
		XCTAssertEqual(image.size.height, 15)
		XCTAssertFalse(needsScroll)
	}

	func testLongLineFitsOrScrolls() {
		let text = String(repeating: "la di da ", count: 14)
		XCTAssertGreaterThanOrEqual(text.count, 120)
		let (image, needsScroll) = LyricsDrawing.lineImage(text, color: white, maxWidth: 400)
		XCTAssertEqual(image.size.height, 10)
		XCTAssertEqual(needsScroll, image.size.width > 400)
		XCTAssertTrue(needsScroll)
		// Never narrower than the text, so nothing clips.
		let natural = PixelText.width(text, font: .regular, pointsPerPixel: 2)
		XCTAssertEqual(image.size.width, CGFloat(natural))
		// A line that fits at 2 pt/px does not scroll.
		let mid = LyricsDrawing.lineImage("hello hello hello", color: white, maxWidth: 200)
		XCTAssertEqual(mid.image.size.height, 10)
		XCTAssertFalse(mid.needsScroll)
	}

	/// Rows containing at least one visible pixel.
	private func inkHeight(_ image: NSImage) -> Int {
		guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return 0 }
		var rows = 0
		for y in 0..<rep.pixelsHigh where (0..<rep.pixelsWide).contains(where: { (rep.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.3 }) {
			rows += 1
		}
		return Int((CGFloat(rows) * image.size.height / CGFloat(rep.pixelsHigh)).rounded())
	}

	/// The lowest and highest rows holding visible ink, in points from the image's bottom.
	private func inkSpan(_ image: NSImage) -> (bottom: CGFloat, top: CGFloat)? {
		guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
		let rows = (0..<rep.pixelsHigh).filter { y in
			(0..<rep.pixelsWide).contains { (rep.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.3 }
		}
		guard let first = rows.first, let last = rows.last else { return nil }
		let scale = image.size.height / CGFloat(rep.pixelsHigh)
		// Bitmap rows count from the top.
		return (image.size.height - CGFloat(last + 1) * scale, image.size.height - CGFloat(first) * scale)
	}

	/// Gary: "make the arabic larger". System-font lines are sized by their ink, not by the
	/// pixel text's cap height: the large size fills the 30 pt bar less a 1 pt margin, the
	/// small one is scaled by 2/3, and neither clips.
	func testArabicUsesSystemFont() throws {
		let (image, needsScroll) = LyricsDrawing.lineImage("مرحبا بك", color: white, maxWidth: 800)
		XCTAssertFalse(needsScroll)
		XCTAssertGreaterThan(image.size.width, 0)
		XCTAssertEqual(image.size.height, 30, "as tall as the bar, so the ink centres in it")
		XCTAssertGreaterThanOrEqual(inkHeight(image), 24)
		for text in ["مرحبا بك", "مرحبا يا صديقي العزيز", "أُغْنِيَّةٌ تَجْرِيبِيَّةٌ", "שלום עולם"] {
			let line = LyricsDrawing.lineImage(text, color: white, maxWidth: 2000).image
			let span = try XCTUnwrap(inkSpan(line), text)
			XCTAssertGreaterThanOrEqual(span.bottom, 0.5, text)
			XCTAssertLessThanOrEqual(span.top, line.size.height - 0.5, text)
			XCTAssertEqual((span.bottom + span.top) / 2, line.size.height / 2, accuracy: 4, text)
		}
		// Forced down to the small size: the same sizing scaled by 2/3, still not clipped.
		let small = LyricsDrawing.lineImage("مرحبا بك مرحبا بك مرحبا بك", color: white, maxWidth: 40)
		XCTAssertTrue(small.needsScroll)
		XCTAssertGreaterThanOrEqual(inkHeight(small.image), 16)
		XCTAssertLessThan(small.image.size.height, image.size.height)
		let smallSpan = try XCTUnwrap(inkSpan(small.image))
		XCTAssertGreaterThanOrEqual(smallSpan.bottom, 0.5)
		XCTAssertLessThanOrEqual(smallSpan.top, small.image.size.height - 0.5)
	}

	/// The raw RGB bytes of the first opaque pixel, read from the image's own bitmap (no colour conversion).
	private func firstInkBytes(_ image: NSImage) -> [UInt8]? {
		guard let rep = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first,
			  let data = rep.bitmapData else { return nil }
		for i in 0..<(rep.pixelsWide * rep.pixelsHigh) where data[i * 4 + 3] == 255 {
			return [data[i * 4], data[i * 4 + 1], data[i * 4 + 2]]
		}
		return nil
	}

	func testCurrentLineIsNearWhiteAndPreviousIsHoodShade() throws {
		let current = LyricsDrawing.lineImage("hello", color: Palette.nearWhite.nsColor, maxWidth: 800).image
		let previous = LyricsDrawing.lineImage("hello", color: Palette.hood.nsColor, maxWidth: 800).image
		for (image, expected) in [(current, Palette.nearWhite), (previous, Palette.hood)] {
			XCTAssertEqual(try XCTUnwrap(firstInkBytes(image)), [expected.red, expected.green, expected.blue])
	}
	}

	func testGlyphRowsAreRectangular() {
		for rows in [LyricsGlyphs.button, LyricsGlyphs.note] {
			XCTAssertEqual(Set(rows.map(\.count)).count, 1)
			XCTAssertTrue(rows.joined().contains("#"))
		}
		XCTAssertEqual(LyricsGlyphs.button.count, 7)
		XCTAssertEqual(LyricsGlyphs.button[0].count, 7)
		XCTAssertEqual(LyricsGlyphs.image(LyricsGlyphs.button, color: white).size, NSSize(width: 14, height: 14))
	}

	private func png(_ draw: (NSRect) -> Void, width: Int, height: Int, scale: Int) throws -> Data {
		let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * scale, pixelsHigh: height * scale,
			bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB,
			bitmapFormat: [], bytesPerRow: 0, bitsPerPixel: 0))
		rep.size = NSSize(width: width, height: height)
		let ctx = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = ctx
		ctx.imageInterpolation = .none
		NSColor.black.setFill()
		NSRect(x: 0, y: 0, width: width, height: height).fill()
		draw(NSRect(x: 0, y: 0, width: width, height: height))
		NSGraphicsContext.restoreGraphicsState()
		return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
	}

	func testWritesPreviewsWhenAsked() throws {
		// Previews are opt-in: xcodebuild passes TEST_RUNNER_LYRICS_PREVIEW_DIR through as LYRICS_PREVIEW_DIR.
		guard let dir = ProcessInfo.processInfo.environment["LYRICS_PREVIEW_DIR"] else {
			throw XCTSkip("Set TEST_RUNNER_LYRICS_PREVIEW_DIR to write previews")
		}
		try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		let lavender = Palette.lavender.nsColor
		// Made-up lines only.
		let ltr = LyricsDrawing.lineImage("under the paper moon tonight", color: white, maxWidth: 700).image
		let rtl = LyricsDrawing.lineImage("مرحبا يا صديقي", color: white, maxWidth: 700).image
		let w = 1085, h = 30

		func place(_ image: NSImage, x: CGFloat, y: CGFloat) {
			image.draw(in: NSRect(x: x, y: y, width: image.size.width, height: image.size.height))
		}
		try png({ _ in place(ltr, x: 8, y: 7.5) }, width: w, height: h, scale: 2)
			.write(to: URL(fileURLWithPath: dir + "/lyrics-ltr.png"))
		try png({ _ in place(rtl, x: CGFloat(w) - 8 - rtl.size.width, y: 7.5) }, width: w, height: h, scale: 2)
			.write(to: URL(fileURLWithPath: dir + "/lyrics-rtl.png"))

		// The full view, per the spec: x-cross centred in 0...40, buddy (native 60 x 30 pt) at x 48,
		// notes just right of the buddy (clear of its crown), previous line hood from x 152,
		// current line ending at x 1077. Same numbers as `LyricsView`.
		let crossRows = ["#...#", ".#.#.", "..#..", ".#.#.", "#...#"]
		let cross = LyricsGlyphs.image(crossRows, color: lavender)
		let note = LyricsGlyphs.image(LyricsGlyphs.note, color: Palette.red.nsColor)
		let buddy = try XCTUnwrap(BuddyArt.shared?.image(.music, 0))
		let current = ltr
		let currentX = 1077 - current.size.width
		let previous = LyricsDrawing.lineImage("walking home through quiet streets", color: Palette.hood.nsColor,
			maxWidth: currentX - 16 - LyricsView.lineStart).image
		XCTAssertLessThan(LyricsView.lineStart + previous.size.width, currentX, "lines overlap")
		let view = try png({ _ in
			place(cross, x: 20 - cross.size.width / 2, y: (30 - cross.size.height) / 2)
			NSImage(cgImage: buddy, size: NSSize(width: 60, height: 30)).draw(in: NSRect(x: 48, y: 0, width: 60, height: 30))
			for origin in LyricsView.noteOrigins {
				place(note, x: origin.x, y: origin.y)
			}
			place(previous, x: LyricsView.lineStart, y: (30 - previous.size.height) / 2)
			place(current, x: currentX, y: (30 - current.size.height) / 2)
		}, width: w, height: h, scale: 2)
		try view.write(to: URL(fileURLWithPath: dir + "/lyrics-view.png"))
		XCTAssertGreaterThan(view.count, 100)
		XCTAssertEqual(buddy.width * 2, 60)
	}

}
