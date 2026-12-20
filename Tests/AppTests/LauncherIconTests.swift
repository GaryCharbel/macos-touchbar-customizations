//
//  LauncherIconTests.swift
//  AppTests
//
//  App icons cropped to their artwork: synthetic images only, nothing read from disk.
//

import XCTest
@testable import TouchbarCustomizations

final class LauncherIconTests: XCTestCase {

	/// A `side` px square image, transparent except an opaque rect (bottom-left origin, px).
	private func image(side: Int, opaque rect: NSRect?) -> NSImage {
		image(width: side, height: side, opaque: rect)
	}

	/// A `width`×`height` px image, transparent except an opaque rect (bottom-left origin, px).
	private func image(width: Int, height: Int, opaque rect: NSRect?) -> NSImage {
		let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
								   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
								   bytesPerRow: 0, bitsPerPixel: 0)!
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
		NSColor.clear.setFill()
		NSRect(x: 0, y: 0, width: width, height: height).fill(using: .copy)
		if let rect {
			NSColor.systemBlue.setFill()
			rect.fill()
		}
		NSGraphicsContext.restoreGraphicsState()
		let image = NSImage(size: NSSize(width: width, height: height))
		image.addRepresentation(rep)
		return image
	}

	private func assertRect(_ a: CGRect, _ b: CGRect, accuracy: CGFloat = 0.01, file: StaticString = #filePath, line: UInt = #line) {
		XCTAssertEqual(a.minX, b.minX, accuracy: accuracy, file: file, line: line)
		XCTAssertEqual(a.minY, b.minY, accuracy: accuracy, file: file, line: line)
		XCTAssertEqual(a.width, b.width, accuracy: accuracy, file: file, line: line)
		XCTAssertEqual(a.height, b.height, accuracy: accuracy, file: file, line: line)
	}

	func testCropsTransparentMargin() {
		// Artwork in the middle half: the crop is that half.
		let icon = image(side: 512, opaque: NSRect(x: 128, y: 128, width: 256, height: 256))
		assertRect(LauncherIcon.contentRect(of: icon), CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
	}

	func testCropIsSquareAroundTheCentre() {
		// 256 x 128 px artwork, centred at (256, 256): a 256 px square around that centre.
		let icon = image(side: 512, opaque: NSRect(x: 128, y: 192, width: 256, height: 128))
		assertRect(LauncherIcon.contentRect(of: icon), CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
	}

	func testDegenerateFallsBackToBigSurInset() {
		let inset = 100.0 / 1024.0
		let expected = CGRect(x: inset, y: inset, width: 1 - 2 * inset, height: 1 - 2 * inset)
		assertRect(LauncherIcon.contentRect(of: image(side: 512, opaque: nil)), expected)
		assertRect(LauncherIcon.contentRect(of: NSImage(size: NSSize(width: 64, height: 64))), expected)
		// A speck is not artwork either.
		assertRect(LauncherIcon.contentRect(of: image(side: 512, opaque: NSRect(x: 250, y: 250, width: 4, height: 4))), expected)
	}

	func testCroppedImageHasCrispRepsAtItsSize() {
		let icon = image(side: 512, opaque: NSRect(x: 128, y: 128, width: 256, height: 256))
		let cropped = LauncherIcon.cropped(icon, side: 28)
		XCTAssertEqual(cropped.size, NSSize(width: 28, height: 28))
		XCTAssertEqual(Set(cropped.representations.map(\.pixelsWide)), [28, 56])
		// The artwork fills it: the corner pixel of the 2x rep is opaque.
		let rep = cropped.representations.compactMap { $0 as? NSBitmapImageRep }.first { $0.pixelsWide == 56 }
		XCTAssertEqual(rep?.colorAt(x: 1, y: 1)?.alphaComponent ?? 0, 1, accuracy: 0.01)
	}

	func testCacheIsHitOnTheSecondCall() {
		let cache = LauncherIconCache(modificationStamp: { _ in Date(timeIntervalSinceReferenceDate: 1) })
		var made = 0
		let make: () -> NSImage = {
			made += 1
			return self.image(side: 256, opaque: NSRect(x: 0, y: 0, width: 256, height: 256))
		}
		let first = cache.icon(forPath: "/Applications/Alpha.app", side: 28, source: make)
		let second = cache.icon(forPath: "/Applications/Alpha.app", side: 28, source: make)
		XCTAssertEqual(made, 1)
		XCTAssertEqual(cache.hits, 1)
		XCTAssertTrue(first === second)
		_ = cache.icon(forPath: "/Applications/Alpha.app", side: 16, source: make)
		XCTAssertEqual(made, 2, "another size is its own entry")
	}

	func testNonSquareSourceUsesItsCentredSquare() {
		// 400×200: the centred square is x 100...300. The block is its middle half.
		let icon = image(width: 400, height: 200, opaque: NSRect(x: 150, y: 50, width: 100, height: 100))
		assertRect(LauncherIcon.contentRect(of: icon), CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
		let cropped = LauncherIcon.cropped(icon, side: 28)
		XCTAssertEqual(cropped.size, NSSize(width: 28, height: 28))
		// Not stretched: the block fills the crop edge to edge in both directions (a stretched
		// crop would leave the left and right quarters transparent).
		let rep = cropped.representations.compactMap { $0 as? NSBitmapImageRep }.first { $0.pixelsWide == 56 }
		for (x, y) in [(4, 28), (51, 28), (28, 4), (28, 51)] {
			XCTAssertEqual(rep?.colorAt(x: x, y: y)?.alphaComponent ?? 0, 1, accuracy: 0.02, "pixel \(x),\(y)")
		}
	}

	func testInvalidSideReturnsTheSourceWithoutCropping() {
		let icon = image(side: 64, opaque: NSRect(x: 16, y: 16, width: 32, height: 32))
		for side in [0, -4, CGFloat.nan, CGFloat.infinity] {
			XCTAssertTrue(LauncherIcon.cropped(icon, side: side) === icon, "side \(side)")
		}
		let cache = LauncherIconCache(modificationStamp: { _ in nil })
		XCTAssertTrue(cache.icon(forPath: "/Applications/Alpha.app", side: .nan, source: { icon }) === icon)
	}

	func testUpdatedAppGetsANewIcon() {
		var stamp = Date(timeIntervalSinceReferenceDate: 100)
		let cache = LauncherIconCache(modificationStamp: { _ in stamp })
		var made = 0
		let make: () -> NSImage = {
			made += 1
			return self.image(side: 256, opaque: NSRect(x: 0, y: 0, width: 256, height: 256))
		}
		let old = cache.icon(forPath: "/Applications/Alpha.app", side: 28, source: make)
		stamp = Date(timeIntervalSinceReferenceDate: 200)
		let new = cache.icon(forPath: "/Applications/Alpha.app", side: 28, source: make)
		XCTAssertEqual(made, 2, "the app changed on disk: crop again")
		XCTAssertFalse(old === new)
		XCTAssertTrue(new === cache.icon(forPath: "/Applications/Alpha.app", side: 28, source: make))
		XCTAssertEqual(made, 2)
	}

	func testSizesShareOneMeasurement() {
		let cache = LauncherIconCache(modificationStamp: { _ in Date(timeIntervalSinceReferenceDate: 1) })
		let make = { self.image(side: 256, opaque: NSRect(x: 64, y: 64, width: 128, height: 128)) }
		_ = cache.icon(forPath: "/Applications/Alpha.app", side: 28, source: make)
		_ = cache.icon(forPath: "/Applications/Alpha.app", side: 16, source: make)
		XCTAssertEqual(cache.measurements, 1, "the 16 pt pane reuses the 28 pt bar's scan")
		_ = cache.icon(forPath: "/Applications/Beta.app", side: 16, source: make)
		XCTAssertEqual(cache.measurements, 2)
	}

	func testStampReadsTheBundleOnDisk() throws {
		// A temporary bundle: its Info.plist date is the stamp; a missing app has none.
		let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		let app = dir.appendingPathComponent("Alpha.app")
		let contents = app.appendingPathComponent("Contents")
		try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: dir) }
		let plist = contents.appendingPathComponent("Info.plist")
		try Data("<plist/>".utf8).write(to: plist)
		let date = Date(timeIntervalSinceReferenceDate: 700_000_000)
		try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: plist.path)
		try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceReferenceDate: 600_000_000)],
											  ofItemAtPath: app.path)
		XCTAssertEqual(LauncherIconCache.bundleStamp(ofAppAt: app.path), date)
		XCTAssertNil(LauncherIconCache.bundleStamp(ofAppAt: dir.appendingPathComponent("Missing.app").path))
	}
}
