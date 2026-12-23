//
//  LyricsDrawing.swift
//  Touchbar Customizations
//
//  Draws one lyric line as an image. Left-to-right text is Silkscreen pixel text, 3 pt per
//  pixel (15 pt tall) when it fits and 2 pt per pixel (10 pt) when it doesn't. Right-to-left
//  text (Arabic, Hebrew) uses the system font, because Silkscreen has no such letters, sized
//  by its ink so it reads as big as the pixel lines. `fittedLine` draws the same system text
//  into a fixed height for Now Playing's title and artist.
//

import AppKit

enum LyricsDrawing {

	/// The image for `text`, and whether it is still wider than `maxWidth` at the smallest size
	/// (the caller then scrolls it). The image is never narrower than the text, so nothing clips.
	static func lineImage(_ text: String, color: NSColor, maxWidth: CGFloat) -> (image: NSImage, needsScroll: Bool) {
		let isRTL = TextDirection.of(text) == .rightToLeft
		var image = render(text, rtl: isRTL, pointsPerPixel: 3, color: color)
		if image.size.width <= maxWidth { return (image, false) }
		image = render(text, rtl: isRTL, pointsPerPixel: 2, color: color)
		return (image, image.size.width > maxWidth)
	}

	private static func render(_ text: String, rtl: Bool, pointsPerPixel: Int, color: NSColor) -> NSImage {
		if rtl {
			let ink = systemInkHeight(pointsPerPixel: pointsPerPixel)
			return fittedLineImage(text, inkHeight: ink, height: ink + 2 * systemMargin, color: color)
		}
		return PixelText.image(text, font: .regular, pointsPerPixel: pointsPerPixel, color: PixelColor(color))
	}

	/// Clear space above and below a system-font lyric line's ink.
	static let systemMargin: CGFloat = 1

	/// How tall a system-font lyric line's ink may be: the 30 pt bar less the margins at 3 pt per
	/// pixel (28 pt), scaled with the pixel size at 2 pt per pixel (18.5 pt, in 0.5 pt steps). The
	/// image adds the margins, so the large one is exactly the bar's height.
	static func systemInkHeight(pointsPerPixel: Int) -> CGFloat {
		let large = LyricsView.height - 2 * systemMargin
		return (large * CGFloat(pointsPerPixel) / 3 * 2).rounded(.down) / 2
	}

	/// One line of system-font text laid out to fit `height` points.
	struct FittedLine {
		let line: CTLine
		/// Where the baseline starts, in the image.
		let origin: CGPoint
		let size: NSSize
		/// The drawn glyphs' bounds, in the image; always inside it.
		let ink: CGRect
	}

	/// The reference for sizing by ink: an alef with hamza (the tallest common Arabic letter)
	/// and a noon (a typical descender). Deeper descenders and stacked marks shrink the font or
	/// move the baseline, so nothing clips.
	static let referenceInkText = "أن"

	/// The reference's ink at 100 pt, measured once.
	private static let referenceInk: CGRect = {
		let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 100, weight: .regular)]
		let line = CTLineCreateWithAttributedString(NSAttributedString(string: referenceInkText, attributes: attributes))
		let ink = CTLineGetImageBounds(line, nil)
		return ink.isEmpty ? CGRect(x: 0, y: -21, width: 0, height: 118) : ink
	}()

	/// Lays out `text` in the system font with natural shaping (Core Text's bidi, so Arabic
	/// joins and reads right to left), sized by ink rather than by cap height. The font starts
	/// at the size whose reference ink (`referenceInkText`) is `inkHeight` tall, in 0.5 pt
	/// steps, and shrinks in 0.5 pt steps until the text's own ink is no taller. The baseline
	/// puts the reference ink in the middle of `height`, unless that would take the ink out of
	/// the middle `inkHeight` points, when it moves just enough to keep it there.
	static func fittedLine(_ text: String, inkHeight: CGFloat, height: CGFloat, color: NSColor) -> FittedLine {
		let ratio = referenceInk.height / 100
		var size = max(1, (inkHeight / ratio * 2).rounded(.down) / 2)
		func makeLine(_ size: CGFloat) -> CTLine {
			let attributes: [NSAttributedString.Key: Any] = [
				.font: NSFont.systemFont(ofSize: size, weight: .regular),
				NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
			]
			return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
		}
		var line = makeLine(size)
		var ink = CTLineGetImageBounds(line, nil)
		while ink.height > inkHeight && size > 1 {
			size = max(1, min(size - 0.5, (size * inkHeight / ink.height * 2).rounded(.down) / 2))
			line = makeLine(size)
			ink = CTLineGetImageBounds(line, nil)
		}
		let scale = size / 100
		let bandBottom = (height - inkHeight) / 2
		let bandTop = bandBottom + inkHeight
		let baseline = (height - referenceInk.height * scale) / 2 - referenceInk.minY * scale
		let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
		let x = ink.isEmpty ? 0 : max(0, -ink.minX)
		let lowest = ink.isEmpty ? baseline : bandBottom - ink.minY
		let highest = ink.isEmpty ? baseline : bandTop - ink.maxY
		let y = min(max(baseline, lowest), max(lowest, highest))
		let width = max(1, ceil(max(x + advance, ink.isEmpty ? 0 : x + ink.maxX)))
		let placed = ink.isEmpty ? CGRect(x: x, y: y, width: 0, height: 0) : ink.offsetBy(dx: x, dy: y)
		return FittedLine(line: line, origin: CGPoint(x: x, y: y), size: NSSize(width: width, height: height), ink: placed)
	}

	/// `fittedLine` drawn anti-aliased into a 2x bitmap, so it looks the same wherever it is
	/// drawn (the pixel labels draw with anti-aliasing off).
	static func fittedLineImage(_ text: String, inkHeight: CGFloat, height: CGFloat, color: NSColor) -> NSImage {
		return draw(fittedLine(text, inkHeight: inkHeight, height: height, color: color))
	}

	/// Draws `fitted` into an image of its size.
	private static func draw(_ fitted: FittedLine) -> NSImage {
		let image = NSImage(size: fitted.size)
		guard let cg = CGContext(data: nil, width: Int(fitted.size.width * 2), height: Int(ceil(fitted.size.height * 2)),
								 bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
								 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
			return image
		}
		cg.scaleBy(x: 2, y: 2)
		cg.setShouldAntialias(true)
		cg.setAllowsAntialiasing(true)
		cg.textMatrix = .identity
		cg.textPosition = fitted.origin
		CTLineDraw(fitted.line, cg)
		guard let cgImage = cg.makeImage() else {
			return image
		}
		let rep = NSBitmapImageRep(cgImage: cgImage)
		rep.size = fitted.size
		image.addRepresentation(rep)
		return image
	}

}
