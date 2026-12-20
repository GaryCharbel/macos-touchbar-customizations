//
//  Palette.swift
//  Touchbar Customizations
//
//  The violet/lavender palette, taken exactly from the buddy sprite sheet.
//

import AppKit

/// An opaque 0xRRGGBB colour.
struct PixelColor: Hashable {
    let rgb: UInt32

    var red: UInt8 { UInt8((rgb >> 16) & 0xff) }
    var green: UInt8 { UInt8((rgb >> 8) & 0xff) }
    var blue: UInt8 { UInt8(rgb & 0xff) }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
    }
    var cgColor: CGColor { nsColor.cgColor }
}

enum Palette {
    static let outline      = PixelColor(rgb: 0x140a2a)
    static let hood         = PixelColor(rgb: 0x5a3fb0)
    static let hoodShade    = PixelColor(rgb: 0x3a2780)
    static let face         = PixelColor(rgb: 0xb7a3ff)
    static let faceShade    = PixelColor(rgb: 0x8c76e6)
    /// The mascot's own gold-and-green crown: a character exception, used nowhere else.
    static let crown        = PixelColor(rgb: 0xe8b23e)
    static let crownShade   = PixelColor(rgb: 0xa8741f)
    static let gem          = PixelColor(rgb: 0x2fd37f)
    /// Red is only for what is live or changing.
    static let red          = PixelColor(rgb: 0xff2e3a)
    static let glow         = PixelColor(rgb: 0xff8a93)
    static let eyeHighlight = PixelColor(rgb: 0xffe3e6)
    static let nearWhite    = PixelColor(rgb: 0xf4f0ff)
    static let mouth        = PixelColor(rgb: 0x2a0c26)
    static let tongue       = PixelColor(rgb: 0xe07a9a)
    static let lavender     = PixelColor(rgb: 0xbbaaf5)

    /// Dark to light, for quantising album covers. Never contains red or glow.
    static let coverRamp: [PixelColor] = [outline, hoodShade, hood, faceShade, face, nearWhite]
}
