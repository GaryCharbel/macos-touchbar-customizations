//
//  PixelFont.swift
//  Touchbar Customizations
//
//  Silkscreen, bundled under Contents/Resources/Fonts. Only used at multiples
//  of 8 pt: one font pixel is then a whole number of device pixels.
//

import AppKit
import CoreText

enum PixelFont {
    case regular, bold

    private var fileName: String {
        switch self {
        case .regular: return "Silkscreen-Regular"
        case .bold: return "Silkscreen-Bold"
        }
    }

    private static let loaded: [PixelFont: CGFont] = {
        var out: [PixelFont: CGFont] = [:]
        for font in [PixelFont.regular, .bold] {
            guard let url = Bundle.main.url(forResource: font.fileName, withExtension: "ttf", subdirectory: "Fonts"),
                  let provider = CGDataProvider(url: url as CFURL),
                  let cg = CGFont(provider) else { continue }
            out[font] = cg
        }
        return out
    }()

    /// Loaded once from `Bundle.main` `Fonts/`; nil when the file is missing.
    var cgFont: CGFont? { PixelFont.loaded[self] }

    private static var registered = false

    /// Makes both fonts available to AppKit by name for this process. Each font is
    /// registered on its own, so one bad font doesn't disable the other. Returns
    /// true when both are usable. Main thread only: `registered` is not locked.
    @discardableResult
    static func registerForAppKit() -> Bool {
        if registered { return true }
        var ok = true
        for font in [PixelFont.regular, .bold] {
            guard let url = Bundle.main.url(forResource: font.fileName, withExtension: "ttf", subdirectory: "Fonts") else {
                ok = false
                continue
            }
            var error: Unmanaged<CFError>?
            if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                // Already registered counts as success.
                let code = error.map { CFErrorGetCode($0.takeRetainedValue()) }
                if code != CFIndex(CTFontManagerError.alreadyRegistered.rawValue) { ok = false }
            }
        }
        registered = ok
        return ok
    }

    /// True for 8, 16, 24 pt...; false for 12 and 13.
    static func isOnGrid(_ size: CGFloat) -> Bool {
        size >= 8 && size.truncatingRemainder(dividingBy: 8) == 0
    }

    func nsFont(size: CGFloat) -> NSFont {
        assert(PixelFont.isOnGrid(size), "Silkscreen only at multiples of 8 pt, got \(size)")
        // Registration is per font; try this one even when the other failed.
        PixelFont.registerForAppKit()
        if let cg = cgFont, let name = cg.postScriptName as String?,
           let font = NSFont(name: name, size: size) {
            return font
        }
        return NSFont.monospacedSystemFont(ofSize: size, weight: self == .bold ? .bold : .regular)
    }
}
