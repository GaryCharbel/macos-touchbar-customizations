//
//  LookStyle.swift
//  Touchbar Customizations
//
//  Shared styling for the AppKit screens: Silkscreen, violet/lavender, no boxes.
//

import AppKit

enum LookStyle {
    static func title(_ label: NSTextField) {
        label.font = PixelFont.bold.nsFont(size: 16)
        label.textColor = Palette.nearWhite.nsColor
    }

    /// Silkscreen regular 8 pt drawn at 2x, so 16 pt.
    static func body(_ label: NSTextField) {
        label.font = PixelFont.regular.nsFont(size: 16)
        label.textColor = Palette.lavender.nsColor
    }

    /// Styles a borderless text button. Change the title later with `setTitle(_:on:)`,
    /// not `button.title`, or the button loses its font and colours.
    static func textButton(_ button: NSButton, size: CGFloat = 16) {
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.setButtonType(.momentaryChange)
        button.font = PixelFont.regular.nsFont(size: size)
        setTitle(button.title, on: button)
    }

    /// Sets the title of a `textButton` and keeps it in Silkscreen and the look colours.
    static func setTitle(_ title: String, on button: NSButton) {
        let size = button.font.map(\.pointSize).flatMap { PixelFont.isOnGrid($0) ? $0 : nil } ?? 16
        let font = PixelFont.regular.nsFont(size: size)
        button.title = title
        button.attributedTitle = NSAttributedString(
            string: title, attributes: [.font: font, .foregroundColor: Palette.lavender.nsColor])
        button.attributedAlternateTitle = NSAttributedString(
            string: title, attributes: [.font: font, .foregroundColor: Palette.nearWhite.nsColor])
    }

    /// A section header: Silkscreen bold 16 pt, lavender.
    static func header(_ label: NSTextField) {
        label.font = PixelFont.bold.nsFont(size: 16)
        label.textColor = Palette.lavender.nsColor
    }

    /// An item's name (a checkbox title, a widget): Silkscreen 16 pt, near-white.
    static func item(_ label: NSTextField) {
        label.font = PixelFont.regular.nsFont(size: 16)
        label.textColor = Palette.nearWhite.nsColor
    }

    /// Small print (descriptions, author, version, ON/OFF): Silkscreen 8 pt, dim lavender.
    static func small(_ label: NSTextField) {
        label.font = PixelFont.regular.nsFont(size: 8)
        label.textColor = Palette.faceShade.nsColor
    }

    /// A pop-up with no bezel and Silkscreen 16 pt text (`PixelPopUpButton` draws its arrow).
    static func popUp(_ popUp: NSPopUpButton) {
        popUp.isBordered = false
        popUp.font = PixelFont.regular.nsFont(size: 16)
        popUp.contentTintColor = Palette.nearWhite.nsColor
    }

    static func window(_ window: NSWindow) {
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Palette.outline.nsColor
    }
}
