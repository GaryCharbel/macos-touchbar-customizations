//
//  LauncherIcon.swift
//  Touchbar Customizations
//
//  App icons cropped to their artwork. macOS icons leave a transparent margin around the
//  artwork (about 100/1024 per side on the Big Sur grid), so at 28 pt the visible icon
//  would be much smaller. The crop is the square around the centre of the alpha bounding
//  box, measured on a 256 px render. Icons are photos, not pixel art: they are redrawn
//  with high-quality interpolation at 1x and 2x.
//

import AppKit

enum LauncherIcon {

	/// The side, in pixels, of the render the alpha bounding box is measured on.
	static let measureSide = 256
	/// The Big Sur icon grid's inset, used when the bounding box tells nothing.
	static let bigSurInset: CGFloat = 100.0 / 1024.0
	/// Alpha above this counts as artwork (out of 255): soft shadows at the edge don't.
	static let alphaThreshold: UInt8 = 12

	private static var fallbackRect: CGRect {
		CGRect(x: bigSurInset, y: bigSurInset, width: 1 - 2 * bigSurInset, height: 1 - 2 * bigSurInset)
	}

	/// The centred square of `image`, in points: a non-square source is cropped, never stretched.
	static func squareRegion(of image: NSImage) -> NSRect {
		let side = min(image.size.width, image.size.height)
		return NSRect(x: (image.size.width - side) / 2, y: (image.size.height - side) / 2, width: side, height: side)
	}

	/// The square to keep, in unit coordinates (0...1, bottom-left origin) of `squareRegion(of:)`.
	static func contentRect(of image: NSImage) -> CGRect {
		let side = measureSide
		guard image.size.width > 0, image.size.height > 0,
			  let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
									  space: CGColorSpaceCreateDeviceRGB(),
									  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
			  let data = context.data else {
			return fallbackRect
		}
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
		image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: squareRegion(of: image),
				   operation: .copy, fraction: 1)
		NSGraphicsContext.restoreGraphicsState()

		let pixels = data.assumingMemoryBound(to: UInt8.self)
		var minX = side, minY = side, maxX = -1, maxY = -1
		for row in 0..<side {
			// Row 0 of the buffer is the top of the image.
			let y = side - 1 - row
			for x in 0..<side where pixels[row * side * 4 + x * 4 + 3] > alphaThreshold {
				minX = min(minX, x); maxX = max(maxX, x)
				minY = min(minY, y); maxY = max(maxY, y)
			}
		}
		let width = maxX - minX + 1, height = maxY - minY + 1
		// Nothing drawn, or a speck: not artwork to crop to.
		guard maxX >= 0, width >= side / 8, height >= side / 8 else {
			return fallbackRect
		}
		let square = CGFloat(max(width, height))
		let centreX = CGFloat(minX) + CGFloat(width) / 2, centreY = CGFloat(minY) + CGFloat(height) / 2
		let x = min(max(0, centreX - square / 2), CGFloat(side) - square)
		let y = min(max(0, centreY - square / 2), CGFloat(side) - square)
		let unit = CGFloat(side)
		return CGRect(x: x / unit, y: y / unit, width: square / unit, height: square / unit)
	}

	/// Whether `side` is a size an icon can be drawn at.
	static func isValidSide(_ side: CGFloat) -> Bool {
		side.isFinite && side > 0
	}

	/// `image` cropped to its artwork, as a `side` pt square with 1x and 2x bitmaps.
	/// An invalid `side` (not finite, or not above 0) returns `image` as it is.
	static func cropped(_ image: NSImage, side: CGFloat) -> NSImage {
		guard isValidSide(side) else {
			return image
		}
		return cropped(image, side: side, to: contentRect(of: image))
	}

	/// `image` cropped to `unit` (from `contentRect(of:)`), as a `side` pt square.
	static func cropped(_ image: NSImage, side: CGFloat, to unit: CGRect) -> NSImage {
		guard isValidSide(side) else {
			return image
		}
		let region = squareRegion(of: image)
		let source = NSRect(x: region.minX + unit.minX * region.width, y: region.minY + unit.minY * region.height,
							width: unit.width * region.width, height: unit.height * region.height)
		let size = NSSize(width: side, height: side)
		let result = NSImage(size: size)
		for scale in [1, 2] {
			let pixels = Int(side) * scale
			guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
											 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
											 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
				  let context = NSGraphicsContext(bitmapImageRep: rep) else { continue }
			NSGraphicsContext.saveGraphicsState()
			NSGraphicsContext.current = context
			context.imageInterpolation = .high
			image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: source, operation: .copy, fraction: 1)
			NSGraphicsContext.restoreGraphicsState()
			rep.size = size
			result.addRepresentation(rep)
		}
		return result
	}
}

/// Cropped icons by app path and size, so a row rebuild doesn't crop again. Main thread only.
/// Each path keeps the bundle's modification stamp: when an app updates in place, its next
/// request crops the new icon and drops the old entries. The artwork's square is measured
/// once per path and stamp, and shared by every size.
final class LauncherIconCache {

	static let shared = LauncherIconCache()

	private struct Entry {
		let stamp: Date?
		let unitRect: CGRect
		var images: [CGFloat: NSImage]
	}

	private let modificationStamp: (String) -> Date?
	private var entries: [String: Entry] = [:]
	/// How many requests were answered from the cache (for tests).
	private(set) var hits = 0
	/// How many artwork measurements were made (for tests).
	private(set) var measurements = 0

	/// `modificationStamp` tells when the app at a path last changed; nil if it can't be read.
	init(modificationStamp: @escaping (String) -> Date? = LauncherIconCache.bundleStamp(ofAppAt:)) {
		self.modificationStamp = modificationStamp
	}

	func icon(forPath path: String, side: CGFloat, source: () -> NSImage) -> NSImage {
		guard LauncherIcon.isValidSide(side) else {
			return source()
		}
		let stamp = modificationStamp(path)
		if let entry = entries[path], entry.stamp == stamp {
			if let cached = entry.images[side] {
				hits += 1
				return cached
			}
			let image = LauncherIcon.cropped(source(), side: side, to: entry.unitRect)
			entries[path]?.images[side] = image
			return image
		}
		let original = source()
		measurements += 1
		let unit = LauncherIcon.contentRect(of: original)
		let image = LauncherIcon.cropped(original, side: side, to: unit)
		entries[path] = Entry(stamp: stamp, unitRect: unit, images: [side: image])
		return image
	}

	/// The later of the bundle's and its `Contents/Info.plist`'s modification dates: an update
	/// rewrites one or the other (a replaced bundle, or new files inside it). Nil if neither reads.
	static func bundleStamp(ofAppAt path: String) -> Date? {
		let app = URL(fileURLWithPath: path)
		let plist = app.appendingPathComponent("Contents/Info.plist")
		let dates = [app, plist].compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
		return dates.max()
	}
}
