//
//  NSMenuItemCustomView.swift
//  Pock
//
//  Created by Pierluigi Galdi on 05/02/21.
//  Copyright © 2021 Pierluigi Galdi. All rights reserved.
//

import Cocoa
import Magnet

@IBDesignable
internal class NSMenuItemCustomView: NSView {

	@IBOutlet internal private(set) weak var view: NSView!
	@IBOutlet internal private(set) weak var mainLabel: NSTextField!
	@IBOutlet internal private(set) weak var keyModifier: NSTextField!
	@IBOutlet internal private(set) weak var keyChar: NSTextField!

	internal weak var item: NSMenuItem?
    
    /// The width the menu needs: the whole title, the key hints (or the submenu arrow) and the
    /// view's side insets. Set from the real text, so the menu is as wide as its widest item.
    override var intrinsicContentSize: NSSize {
        var orig = super.intrinsicContentSize
        refreshTexts()
        // As wide as the bold title, which the highlighted row uses, so it is never clipped.
        let text = mainLabel.stringValue as NSString
        let title = ceil(max(
            text.size(withAttributes: [.font: PixelFont.regular.nsFont(size: 16)]).width,
            text.size(withAttributes: [.font: PixelFont.bold.nsFont(size: 16)]).width))
        keyModifier.sizeToFit()
        keyChar.sizeToFit()
        var trailing: CGFloat = 0
        if item?.submenu != nil {
            trailing = 24
        } else if item?.keyEquivalent.isEmpty == false {
            trailing = 10 + max(30, keyModifier.frame.width + keyChar.frame.width)
        }
        orig.width = 9 + 4 + title + trailing + 7 + 4
        return orig
    }

    /// Titles and hints are set when the view is made, not when it reaches a window: the menu
    /// measures its items before any window exists.
    private func refreshTexts() {
        mainLabel.stringValue = item?.title ?? ""
        let hasHints = item?.submenu == nil && item?.keyEquivalent.isEmpty == false
        keyModifier.superview?.isHidden = !hasHints
        guard hasHints else {
            keyModifier.stringValue = ""
            keyChar.stringValue = ""
            return
        }
        keyModifier.stringValue = item?.keyEquivalentModifierMask.keyEquivalentStrings().joined() ?? ""
        keyChar.stringValue = item?.keyEquivalent.uppercased() ?? ""
    }

	internal static func new(title: String, target: AnyObject?, selector: Selector?, keyEquivalent: String?, isAlternate: Bool = false, height: CGFloat = 23) -> NSMenuItem {
		let item = NSMenuItem(title: title, action: selector, keyEquivalent: keyEquivalent ?? "")
		item.target = target
		item.isAlternate = isAlternate
		item.view = NSMenuItemCustomView(item: item, height: height)
		return item
	}
	
	convenience init(item: NSMenuItem, height: CGFloat = 23) {
		self.init(frame: .zero)
		self.item = item
		PrivateAPI.setMenuItemViewHandlesEvents(self.item, false)
		self.translatesAutoresizingMaskIntoConstraints = false
		self.heightAnchor.constraint(equalToConstant: height).isActive = true
		let frameworkBundle = Bundle(for: Self.self)
		guard frameworkBundle.loadNibNamed(String(Self.self), owner: self, topLevelObjects: nil) else {
			fatalError("[NSMenuItemCustomView] Can't find nib for name: `\(String(Self.self)))`")
		}
		addSubview(view)
		view.translatesAutoresizingMaskIntoConstraints = false
		view.leadingAnchor.constraint(equalTo: leadingAnchor).isActive = true
		view.trailingAnchor.constraint(equalTo: trailingAnchor).isActive = true
		view.topAnchor.constraint(equalTo: topAnchor).isActive = true
		view.bottomAnchor.constraint(equalTo: bottomAnchor).isActive = true
		// The look: Silkscreen 16 pt, near-white. Key hints keep the system face, because
		// Silkscreen has no command, control or option glyphs and would fall back to another font.
		let font = PixelFont.regular.nsFont(size: 16)
		mainLabel.font = font
		mainLabel.textColor = Palette.nearWhite.nsColor
		self.item?.attributedTitle = NSAttributedString(
			string: self.item?.title ?? "",
			attributes: [.font: font, .foregroundColor: Palette.nearWhite.nsColor])
		layoutSubtreeIfNeeded()
	}

	/// The selected-row marker: the ▸ pixel arrow (3x5 cells of 2 pt) before the title.
	static let marker = PixelMask.selectionMarker

	/// The highlighted row's title is bold near-white (with the marker); the others regular.
	func applyHighlight(_ highlighted: Bool) {
		let font = (highlighted ? PixelFont.bold : PixelFont.regular).nsFont(size: 16)
		if mainLabel.font != font {
			mainLabel.font = font
		}
		mainLabel.textColor = Palette.nearWhite.nsColor
	}

	override func viewWillDraw() {
		// Before drawing, so the label is laid out with the bold font in this same pass.
		applyHighlight(item?.isHighlighted == true)
		layoutSubtreeIfNeeded()
		super.viewWillDraw()
	}

	override func draw(_ dirtyRect: NSRect) {
		Palette.outline.nsColor.setFill()
		dirtyRect.fill()
		super.draw(dirtyRect)
		if item?.isHighlighted == true {
			let originY = ((bounds.height - 10) / 2).rounded()
			Self.marker.fill(at: NSPoint(x: 1, y: originY), pointsPerPixel: 2, color: Palette.nearWhite, flipped: isFlipped)
		}
		guard item?.submenu == nil, item?.keyEquivalent.isEmpty == false else {
			keyModifier.isHidden = true
			keyChar.isHidden = true
			return
		}
		keyModifier.textColor = item?.isHighlighted == true ? Palette.nearWhite.nsColor : Palette.faceShade.nsColor
		keyChar.textColor = item?.isHighlighted == true ? Palette.nearWhite.nsColor : Palette.faceShade.nsColor
	}

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		refreshTexts()
	}
}
