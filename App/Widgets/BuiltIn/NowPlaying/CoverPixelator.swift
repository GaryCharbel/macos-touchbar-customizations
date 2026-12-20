//
//  CoverPixelator.swift
//  Touchbar Customizations
//
//  Turns an album cover into 15 x 15 pixels of the violet ramp (drawn at 2 pt per pixel,
//  30 x 30 pt on the row), and draws the "?" placeholder shown while no cover is ready.
//  No red: `Palette.coverRamp` has none.
//

import CoreGraphics
import Foundation

enum CoverPixelator {

	/// Pixels per side of a cover.
	static let side = 15

	/// Rec. 709 luma (0...1) to an index into `Palette.coverRamp`: six equal bands.
	static func band(luma: Double) -> Int {
		guard luma.isFinite else {
			return 0
		}
		let count = Palette.coverRamp.count
		return min(count - 1, max(0, Int(luma * Double(count))))
	}

	/// A 15 x 15 image. Each pixel is the mean colour of its block of `image`, mapped by
	/// luma to the cover ramp. `nil` only if CoreGraphics can't make a bitmap.
	static func pixelate(_ image: CGImage) -> CGImage? {
		let width = max(1, image.width)
		let height = max(1, image.height)
		guard let pixels = rgba(image, width: width, height: height) else {
			return nil
		}
		var cells = [PixelColor](repeating: Palette.coverRamp[0], count: side * side)
		for row in 0..<side {
			// Block bounds; at least one source pixel even for images under 15 px.
			let y0 = min(height - 1, row * height / side)
			let y1 = max(y0 + 1, (row + 1) * height / side)
			for column in 0..<side {
				let x0 = min(width - 1, column * width / side)
				let x1 = max(x0 + 1, (column + 1) * width / side)
				var red = 0, green = 0, blue = 0
				for y in y0..<y1 {
					for x in x0..<x1 {
						let i = (y * width + x) * 4
						red += Int(pixels[i])
						green += Int(pixels[i + 1])
						blue += Int(pixels[i + 2])
					}
				}
				let count = Double((y1 - y0) * (x1 - x0) * 255)
				let luma = 0.2126 * Double(red) / count + 0.7152 * Double(green) / count + 0.0722 * Double(blue) / count
				cells[row * side + column] = Palette.coverRamp[band(luma: luma)]
			}
		}
		return makeImage(cells)
	}

	/// The placeholder: a violet hatch inside a hood-coloured border, with a "?".
	/// `nil` only if CoreGraphics can't make a 15 x 15 bitmap; the slot then stays empty.
	static let placeholder: CGImage? = {
		let question = ["###", "..#", ".#.", "...", ".#."]
		var cells = [PixelColor]()
		for y in 0..<side {
			for x in 0..<side {
				var color = ((x + y) / 2) % 2 == 0 ? Palette.hoodShade : Palette.outline
				if x == 0 || y == 0 || x == side - 1 || y == side - 1 {
					color = Palette.hood
				}
				if (5..<8).contains(x), (5..<10).contains(y), Array(question[y - 5])[x - 5] == "#" {
					color = Palette.face
				}
				cells.append(color)
			}
		}
		return makeImage(cells)
	}()

	// MARK: Bitmaps

	private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

	/// `image` drawn into an sRGB RGBA buffer, opaque black behind transparency.
	private static func rgba(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
		var bytes = [UInt8](repeating: 0, count: width * height * 4)
		let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
			guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
										  bytesPerRow: width * 4, space: colorSpace,
										  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
				return false
			}
			context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
			context.fill(CGRect(x: 0, y: 0, width: width, height: height))
			context.interpolationQuality = .none
			context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
			return true
		}
		return drawn ? bytes : nil
	}

	/// A 15 x 15 opaque image from cells listed row by row from the top.
	private static func makeImage(_ cells: [PixelColor]) -> CGImage? {
		var bytes = [UInt8]()
		bytes.reserveCapacity(cells.count * 4)
		for cell in cells {
			bytes += [cell.red, cell.green, cell.blue, 255]
		}
		guard let provider = CGDataProvider(data: Data(bytes) as CFData) else {
			return nil
		}
		return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
					   space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
					   provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
	}

}
