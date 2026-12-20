//
//  PixelText.swift
//  Touchbar Customizations
//
//  Silkscreen rasterised at 8 px with no antialiasing, one bit per font pixel,
//  then scaled by whole numbers. Nothing is ever resampled.
//

import AppKit
import CoreText

struct PixelMask: Equatable {
    let width: Int
    let height: Int
    let bits: [Bool]
}

enum PixelText {
    /// Rows from cap top to baseline.
    static let rows = 5
    /// Rows under the baseline that Now Playing keeps (Q, comma, underscore, & $ |).
    /// Silkscreen needs exactly one for ASCII.
    static let descenderRows = 1

    /// The 5-row mask, made as the buddy sheet generator does, plus `descenderRows` rows
    /// under the baseline (0 by default: the cap rows only). At most 4.
    static func mask(_ text: String, font: PixelFont, descenderRows: Int = 0) -> PixelMask {
        let height = rows + min(4, max(0, descenderRows))
        guard let cg = font.cgFont else { return PixelMask(width: 0, height: height, bits: []) }
        let ct = CTFontCreateWithGraphicsFont(cg, 8, nil, nil)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [.font: ct, .foregroundColor: NSColor.white]))
        let mw = Int(ceil(CTLineGetTypographicBounds(line, nil, nil, nil))) + 2, mh = 12
        guard let ctx = CGContext(data: nil, width: mw, height: mh, bitsPerComponent: 8, bytesPerRow: mw * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return PixelMask(width: 0, height: height, bits: []) }
        ctx.setShouldAntialias(false)
        ctx.setAllowsFontSmoothing(false)
        ctx.setShouldSmoothFonts(false)
        ctx.textPosition = CGPoint(x: 0, y: 3)
        CTLineDraw(line, ctx)
        let p = data.assumingMemoryBound(to: UInt8.self)
        var on = [Bool](repeating: false, count: mw * mh)
        var maxX = -1
        for y in 0..<mh {
            for x in 0..<mw where p[y * mw * 4 + x * 4 + 3] >= 128 {
                on[y * mw + x] = true
                maxX = max(maxX, x)
            }
        }
        guard maxX >= 0 else { return PixelMask(width: 0, height: height, bits: []) }
        // Baseline at y=3 from the bottom, so row mh-4 top-down; caps are 5 rows above it,
        // and the 4 canvas rows under the baseline hold any descenders.
        let top = mh - 4 - 4
        let w = maxX + 1
        var out = [Bool](repeating: false, count: w * height)
        for y in 0..<height { for x in 0..<w { out[y * w + x] = on[(top + y) * mw + x] } }
        return PixelMask(width: w, height: height, bits: out)
    }

    static func width(_ text: String, font: PixelFont, pointsPerPixel: Int) -> Int {
        mask(text, font: font).width * pointsPerPixel
    }

    /// One 2x bitmap rep; each font pixel is a block of 2*ppp device pixels square.
    static func image(_ text: String, font: PixelFont, pointsPerPixel: Int, color: PixelColor,
                      descenderRows: Int = 0) -> NSImage {
        image(mask(text, font: font, descenderRows: descenderRows), pointsPerPixel: pointsPerPixel, color: color)
    }

    /// The same 2x bitmap for a mask built elsewhere (the clock composes its own).
    static func image(_ m: PixelMask, pointsPerPixel: Int, color: PixelColor) -> NSImage {
        let block = 2 * pointsPerPixel
        let pw = m.width * block, ph = m.height * block
        let size = NSSize(width: m.width * pointsPerPixel, height: m.height * pointsPerPixel)
        guard pw > 0, ph > 0,
              let raw = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .calibratedRGB, bitmapFormat: [], bytesPerRow: pw * 4,
                                         bitsPerPixel: 32),
              // Retag without converting, so the bytes are sRGB exactly as written.
              let rep = raw.retagging(with: .sRGB),
              let buf = rep.bitmapData else { return NSImage(size: size) }
        rep.size = size
        let r = color.red, g = color.green, b = color.blue
        for py in 0..<ph {
            for px in 0..<pw {
                let o = py * pw * 4 + px * 4
                if m.bits[(py / block) * m.width + px / block] {
                    buf[o] = r; buf[o + 1] = g; buf[o + 2] = b; buf[o + 3] = 255
                } else {
                    buf[o] = 0; buf[o + 1] = 0; buf[o + 2] = 0; buf[o + 3] = 0
                }
            }
        }
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}
