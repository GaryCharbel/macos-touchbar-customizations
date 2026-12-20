//
//  CoverPixelatorTests.swift
//  AppTests
//
//  Covers become 15 x 15 pixels in the violet ramp. Images are made here.
//

import XCTest
@testable import TouchbarCustomizations

final class CoverPixelatorTests: XCTestCase {

	/// A `side` x `side` image filled by `color(x, y)` (x, y from the top left), sRGB.
	static func image(side: Int, color: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage {
		var bytes = [UInt8](repeating: 255, count: side * side * 4)
		for y in 0..<side {
			for x in 0..<side {
				let (r, g, b) = color(x, y)
				let i = (y * side + x) * 4
				bytes[i] = r; bytes[i + 1] = g; bytes[i + 2] = b; bytes[i + 3] = 255
			}
		}
		let provider = CGDataProvider(data: Data(bytes) as CFData)!
		return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
					   space: CGColorSpace(name: CGColorSpace.sRGB)!,
					   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
					   provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
	}

	/// Every pixel of `image` as 0xRRGGBB, rows from the top; empty for `nil`.
	static func pixels(_ image: CGImage?) -> [UInt32] {
		guard let image else {
			XCTFail("no image")
			return []
		}
		let width = image.width, height = image.height
		var bytes = [UInt8](repeating: 0, count: width * height * 4)
		let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
								space: CGColorSpace(name: CGColorSpace.sRGB)!,
								bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
		context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
		return (0..<(width * height)).map { i in
			UInt32(bytes[i * 4]) << 16 | UInt32(bytes[i * 4 + 1]) << 8 | UInt32(bytes[i * 4 + 2])
		}
	}

	private func solid(_ v: UInt8, side: Int = 60) -> CGImage {
		return Self.image(side: side) { _, _ in (v, v, v) }
	}

	func testOutputIs15x15() {
		for side in [1, 7, 15, 60, 64, 300] {
			let out = CoverPixelator.pixelate(solid(128, side: side))
			XCTAssertEqual(out?.width, 15, "\(side)")
			XCTAssertEqual(out?.height, 15, "\(side)")
		}
	}

	func testBlackMapsToOutline() {
		XCTAssertEqual(Set(Self.pixels(CoverPixelator.pixelate(solid(0)))), [Palette.outline.rgb])
	}

	func testWhiteMapsToNearWhite() {
		XCTAssertEqual(Set(Self.pixels(CoverPixelator.pixelate(solid(255)))), [Palette.nearWhite.rgb])
	}

	/// Six equal luma bands, dark to light.
	func testBandsFollowLuma() {
		let ramp = Palette.coverRamp.map(\.rgb)
		XCTAssertEqual(CoverPixelator.band(luma: 0), 0)
		XCTAssertEqual(CoverPixelator.band(luma: 0.16), 0)
		XCTAssertEqual(CoverPixelator.band(luma: 0.17), 1)
		XCTAssertEqual(CoverPixelator.band(luma: 0.5), 3)
		XCTAssertEqual(CoverPixelator.band(luma: 0.84), 5)
		XCTAssertEqual(CoverPixelator.band(luma: 1), 5)
		XCTAssertEqual(CoverPixelator.band(luma: .nan), 0)
		// Pure red has Rec. 709 luma 0.2126: band 1, never a red pixel.
		let red = Self.image(side: 30) { _, _ in (255, 0, 0) }
		XCTAssertEqual(Set(Self.pixels(CoverPixelator.pixelate(red))), [ramp[1]])
		// Pure green, luma 0.7152: band 4.
		let green = Self.image(side: 30) { _, _ in (0, 255, 0) }
		XCTAssertEqual(Set(Self.pixels(CoverPixelator.pixelate(green))), [ramp[4]])
	}

	/// Each output pixel is the mean of its block: a left-black, right-white image keeps
	/// its halves, and a fine checkerboard averages to mid grey.
	func testBlockMean() {
		let halves = Self.image(side: 30) { x, _ in x < 16 ? (0, 0, 0) : (255, 255, 255) }
		let out = Self.pixels(CoverPixelator.pixelate(halves))
		XCTAssertEqual(out[0], Palette.outline.rgb)
		XCTAssertEqual(out[14], Palette.nearWhite.rgb)
		let checker = Self.image(side: 30) { x, y in (x + y) % 2 == 0 ? (0, 0, 0) : (255, 255, 255) }
		XCTAssertEqual(Set(Self.pixels(CoverPixelator.pixelate(checker))), [Palette.faceShade.rgb])
	}

	func testOnlyRampColours() {
		let busy = Self.image(side: 64) { x, y in (UInt8(x * 4), UInt8(y * 4), UInt8((x * y) % 256)) }
		let used = Set(Self.pixels(CoverPixelator.pixelate(busy)))
		XCTAssertTrue(used.isSubset(of: Set(Palette.coverRamp.map(\.rgb))))
		XCTAssertFalse(used.contains(Palette.red.rgb))
		XCTAssertFalse(used.contains(Palette.glow.rgb))
		XCTAssertGreaterThan(used.count, 2)
	}

	func testDeterministic() {
		let busy = Self.image(side: 64) { x, y in (UInt8(x * 4), UInt8(y * 4), UInt8((x * y) % 256)) }
		XCTAssertEqual(Self.pixels(CoverPixelator.pixelate(busy)), Self.pixels(CoverPixelator.pixelate(busy)))
	}

	/// The "?" placeholder: 15 x 15, ramp colours only, a hood border.
	func testPlaceholder() throws {
		let placeholder = try XCTUnwrap(CoverPixelator.placeholder)
		XCTAssertEqual(placeholder.width, 15)
		XCTAssertEqual(placeholder.height, 15)
		let pixels = Self.pixels(placeholder)
		XCTAssertTrue(Set(pixels).isSubset(of: Set(Palette.coverRamp.map(\.rgb))))
		XCTAssertEqual(pixels[0], Palette.hood.rgb)
		XCTAssertEqual(pixels[15 * 5 + 5], Palette.face.rgb, "top-left of the ?")
		XCTAssertEqual(pixels[15 * 9 + 6], Palette.face.rgb, "the dot")
		XCTAssertEqual(pixels[15 * 8 + 6], Palette.outline.rgb, "the gap above the dot is hatch")
		XCTAssertEqual(pixels[15 * 2 + 2], Palette.hoodShade.rgb, "hatch, dark violet")
		XCTAssertEqual(pixels[15 * 1 + 1], Palette.outline.rgb, "hatch, outline")
	}

}
