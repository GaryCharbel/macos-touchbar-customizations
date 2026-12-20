//
//  NSFilterTextField.swift
//  Pock
//
//  Created by Pierluigi Galdi on 26/06/21.
//

import Foundation

class NSTextFieldWithShortcuts: NSTextField {
    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let commandKeyFlags = NSEvent.ModifierFlags.command.rawValue
        let indipendentFlagsMask = NSEvent.ModifierFlags.deviceIndependentFlagsMask.rawValue
        guard event.type == .keyDown, event.modifierFlags.rawValue & indipendentFlagsMask == commandKeyFlags else {
            return false
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "x":
            return NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: self)
        case "c":
            return NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: self)
        case "v":
            return NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: self)
            
        default:
            return false
        }
    }
}

class NSFilterTextField: NSView {
    
    // MARK: UI Elements
    
    @IBOutlet public private(set) weak var textField: NSTextFieldWithShortcuts!
    @IBOutlet public private(set) weak var occurrenciesCountLabel: NSTextField!
    @IBOutlet public private(set) weak var clearButton: NSButton!
    
    // MARK: Overrides
    
    override func awakeFromNib() {
        super.awakeFromNib()
        // The look: no box around the field, Silkscreen text.
        textField.focusRingType = .none
        textField.drawsBackground = false
        textField.isBezeled = false
        textField.font = PixelFont.regular.nsFont(size: 16)
        textField.textColor = Palette.nearWhite.nsColor
        textField.stringValue = ""
        textField.placeholderAttributedString = NSAttributedString(
            string: "debug.console.filter".localized.uppercased(),
            attributes: [.font: PixelFont.regular.nsFont(size: 16), .foregroundColor: Palette.faceShade.nsColor])
        occurrenciesCountLabel.font = PixelFont.regular.nsFont(size: 8)
        occurrenciesCountLabel.textColor = Palette.faceShade.nsColor
        // The pixel cross (faceShade, lavender while pressed) replaces the system symbol.
        clearButton.title = ""
        clearButton.isBordered = false
        clearButton.bezelStyle = .regularSquare
        clearButton.setButtonType(.momentaryChange)
        clearButton.imageScaling = .scaleNone
        clearButton.imagePosition = .imageOnly
        clearButton.image = PixelText.image(.clearCross, pointsPerPixel: 2, color: Palette.faceShade)
        clearButton.alternateImage = PixelText.image(.clearCross, pointsPerPixel: 2, color: Palette.lavender)
        clearButton.setAccessibilityLabel("debug.console.clear-filter".localized)
        clearButton.toolTip = "debug.console.clear-filter".localized
        // The magnifier before the field replaces the system search icon.
        if let row = textField.superview as? NSStackView, !row.arrangedSubviews.contains(where: { $0 is PixelMaskView }) {
            row.arrangedSubviews.compactMap { $0 as? NSImageView }.forEach { $0.isHidden = true }
            let glyph = PixelMaskView(mask: .magnifier, color: Palette.lavender)
            glyph.setContentHuggingPriority(.required, for: .horizontal)
            row.insertArrangedSubview(glyph, at: 0)
            row.setCustomSpacing(8, after: glyph)
        }
        setNumberOfOccurrencies(0)
    }
 
    // MARK: Actions
    
    public func setNumberOfOccurrencies(_ number: Int) {
        occurrenciesCountLabel.stringValue = "\(number)"
        occurrenciesCountLabel.isHidden = textField.stringValue.isEmpty
        clearButton.isHidden = textField.stringValue.isEmpty
    }
    
}
