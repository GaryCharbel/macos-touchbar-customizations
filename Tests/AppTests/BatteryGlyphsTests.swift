//
//  BatteryGlyphsTests.swift
//  Touchbar Customizations
//

import AppKit
import XCTest
@testable import TouchbarCustomizations

final class BatteryGlyphsTests: XCTestCase {

	private func filled(_ rows: [String]) -> Int {
		// Interior only: the outline is the same at every level.
		rows.dropFirst().dropLast().reduce(0) { total, row in
			total + row.dropFirst().prefix(BatteryGlyphs.interiorWidth).filter { $0 == "#" }.count
		}
	}

	func testGlyphsSameSizeAtEveryLevel() {
		let first = BatteryGlyphs.battery(percent: 0)
		for percent in 0...100 {
			let g = BatteryGlyphs.battery(percent: percent)
			XCTAssertEqual(g.count, first.count)
			XCTAssertEqual(Set(g.map(\.count)), Set([first[0].count]), "ragged at \(percent)")
		}
	}

	func testFillGrowsWithLevel() {
		var previous = 0
		for percent in 0...100 {
			let n = filled(BatteryGlyphs.battery(percent: percent))
			XCTAssertGreaterThanOrEqual(n, previous, "not monotonic at \(percent)")
			previous = n
		}
		XCTAssertEqual(filled(BatteryGlyphs.battery(percent: 0)), 0)
		XCTAssertEqual(filled(BatteryGlyphs.battery(percent: 1)), BatteryGlyphs.interiorHeight)
		XCTAssertEqual(filled(BatteryGlyphs.battery(percent: 100)), BatteryGlyphs.interiorWidth * BatteryGlyphs.interiorHeight)
		XCTAssertEqual(filled(BatteryGlyphs.battery(percent: 500)), filled(BatteryGlyphs.battery(percent: 100)))
	}

	func testIconFitsTheBar() {
		let g = BatteryGlyphs.battery(percent: 50)
		XCTAssertLessThanOrEqual(g.count * BatteryGlyphs.pointsPerPixel, 30)
		XCTAssertEqual(BatteryGlyphs.pointsPerPixel, 2)
		let width = (g[0].count + BatteryGlyphs.bolt[0].count + BatteryGlyphs.boltGap) * BatteryGlyphs.pointsPerPixel
		XCTAssertLessThanOrEqual(width, 24)
		XCTAssertEqual(Set(BatteryGlyphs.bolt.map(\.count)).count, 1)
	}

	func testViewWidths() {
		XCTAssertEqual(BatteryView.width(showsPercent: true), 74)  // 24 icon + 4 gap + "100%" at 46 pt (2 pt/px)
		XCTAssertEqual(BatteryView.width(showsPercent: false), 24)
		XCTAssertGreaterThan(BatteryView.width(showsPercent: true), BatteryView.width(showsPercent: false))
	}

	func testViewDrawsEachStateAndWritesPreviews() throws {
		let states: [(String, BatteryState, Bool)] = [
			("normal-64", BatteryState(hasBattery: true, percent: 64, isCharging: false, isOnAC: false), true),
			("low-18", BatteryState(hasBattery: true, percent: 18, isCharging: false, isOnAC: false), true),
			("critical-7", BatteryState(hasBattery: true, percent: 7, isCharging: false, isOnAC: false), true),
			("charging-40", BatteryState(hasBattery: true, percent: 40, isCharging: true, isOnAC: true), true),
			("plugged-100", BatteryState(hasBattery: true, percent: 100, isCharging: false, isOnAC: true), true),
			("icon-only", BatteryState(hasBattery: true, percent: 64, isCharging: false, isOnAC: false), false)
		]
		// Previews are opt-in: with the variable unset nothing is written. xcodebuild passes
		// TEST_RUNNER_BATTERY_PREVIEW_DIR through to the test process as BATTERY_PREVIEW_DIR.
		let dir = ProcessInfo.processInfo.environment["BATTERY_PREVIEW_DIR"]
		if let dir { try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true) }
		var strip: [(NSBitmapImageRep, CGFloat)] = []
		for (name, state, showsPercent) in states {
			let view = BatteryView(frame: NSRect(x: 0, y: 0, width: BatteryView.width(showsPercent: showsPercent), height: 30))
			view.update(state: state, look: BatteryLook.make(state, reduceMotion: false), showsPercent: showsPercent, blinkOn: true)
			let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
			view.cacheDisplay(in: view.bounds, to: rep)
			let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
			let black = try XCTUnwrap(onBlack(rep, width: view.bounds.width))
			XCTAssertGreaterThan(black.count, 100)
			if let dir {
				try png.write(to: URL(fileURLWithPath: dir + "/\(name).png"))
				try black.write(to: URL(fileURLWithPath: dir + "/\(name)-on-black.png"))
			}
			strip.append((rep, view.bounds.width))
			XCTAssertGreaterThan(png.count, 100)
		}
		let stripPNG = try renderStrip(strip)
		XCTAssertGreaterThan(stripPNG.count, 100)
		if let dir { try stripPNG.write(to: URL(fileURLWithPath: dir + "/strip-with-clock.png")) }
		// blinkOn false draws nothing at all.
		let state = BatteryState(hasBattery: true, percent: 5, isCharging: false, isOnAC: false)
		let view = BatteryView(frame: NSRect(x: 0, y: 0, width: 66, height: 30))
		view.update(state: state, look: BatteryLook.make(state, reduceMotion: false), showsPercent: true, blinkOn: false)
		let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
		view.cacheDisplay(in: view.bounds, to: rep)
		for x in 0..<rep.pixelsWide { for y in 0..<rep.pixelsHigh {
			XCTAssertEqual(rep.colorAt(x: x, y: y)?.alphaComponent ?? 0, 0, accuracy: 0.001)
		} }
	}

	/// The bitmap on the Touch Bar's black, at 2 px per point.
	private func onBlack(_ rep: NSBitmapImageRep, width: CGFloat) -> Data? {
		let w = Int(width * 2), h = 60
		guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
								  space: CGColorSpace(name: CGColorSpace.sRGB)!,
								  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
			  let image = rep.cgImage else { return nil }
		ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
		ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
		ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
		guard let out = ctx.makeImage() else { return nil }
		return NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:])
	}

	/// All six states in a row, the pixel clock at the right for scale.
	private func renderStrip(_ items: [(NSBitmapImageRep, CGFloat)]) throws -> Data {
		let gap: CGFloat = 16
		let clock = PixelText.image("12:34:56", font: .regular, pointsPerPixel: 2, color: Palette.lavender)
		let total = items.reduce(0) { $0 + $1.1 + gap } + clock.size.width + gap
		let w = Int(total * 2), h = 60
		let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
										  space: CGColorSpace(name: CGColorSpace.sRGB)!,
										  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
		ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
		ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
		var x: CGFloat = gap
		for (rep, width) in items {
			if let image = rep.cgImage { ctx.draw(image, in: CGRect(x: x * 2, y: 0, width: width * 2, height: 60)) }
			x += width + gap
		}
		var rect = CGRect(x: x * 2, y: 18, width: clock.size.width * 2, height: clock.size.height * 2)
		if let image = clock.cgImage(forProposedRect: &rect, context: nil, hints: nil) { ctx.draw(image, in: rect) }
		let png = try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(ctx.makeImage())).representation(using: .png, properties: [:]))
		return png
	}
}
