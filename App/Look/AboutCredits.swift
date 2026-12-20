//
//  AboutCredits.swift
//  Touchbar Customizations
//
//  The text of the About window's credits area, from Credits.rtf with every colour pinned to
//  the palette.
//

import AppKit

enum AboutCredits {
    static let allowedColours: [PixelColor] = [Palette.lavender, Palette.nearWhite, Palette.faceShade]

    static func attributed(bundle: Bundle = .main) -> NSAttributedString {
        PixelFont.registerForAppKit()
        guard let url = bundle.url(forResource: "Credits", withExtension: "rtf"),
              let source = try? NSAttributedString(url: url, options: [:], documentAttributes: nil) else {
            return NSAttributedString(string: "")
        }
        let out = NSMutableAttributedString(attributedString: source)
        let whole = NSRange(location: 0, length: out.length)
        // Anything without a colour is lavender; anything else snaps to the nearest palette colour.
        out.addAttribute(.foregroundColor, value: Palette.lavender.nsColor, range: whole)
        source.enumerateAttribute(.foregroundColor, in: whole) { value, range, _ in
            guard let colour = (value as? NSColor)?.usingColorSpace(.sRGB) else { return }
            let nearest = allowedColours.min { distance($0, colour) < distance($1, colour) } ?? Palette.lavender
            out.addAttribute(.foregroundColor, value: nearest.nsColor, range: range)
        }
        return out
    }

    private static func distance(_ palette: PixelColor, _ colour: NSColor) -> CGFloat {
        let p = palette.nsColor
        let r = p.redComponent - colour.redComponent, g = p.greenComponent - colour.greenComponent
        let b = p.blueComponent - colour.blueComponent
        return r * r + g * g + b * b
    }
}
