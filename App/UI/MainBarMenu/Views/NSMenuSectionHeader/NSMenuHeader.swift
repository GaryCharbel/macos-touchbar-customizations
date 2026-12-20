//
//  NSMenuHeader.swift
//  Pock
//
//  Created by Pierluigi Galdi on 03/04/21.
//

import Cocoa

@IBDesignable
internal class NSMenuHeader: NSView {

	@IBOutlet internal private(set) weak var view: NSView!
	@IBOutlet internal private(set) weak var mainLabel: NSTextField!

	internal weak var item: NSMenuItem?
	
	internal static func new(title: String, height: CGFloat = 28) -> NSMenuItem {
		let item = NSMenuItem(title: title.uppercased(), action: nil, keyEquivalent: "")
		item.view = NSMenuHeader(item: item, height: height)
		return item
	}

	convenience init(item: NSMenuItem, height: CGFloat = 28) {
		self.init(frame: .zero)
		self.item = item
		PrivateAPI.setMenuItemViewHandlesEvents(self.item, false)
		self.translatesAutoresizingMaskIntoConstraints = false
		self.heightAnchor.constraint(equalToConstant: height).isActive = true
		let frameworkBundle = Bundle(for: Self.self)
		guard frameworkBundle.loadNibNamed(String(Self.self), owner: self, topLevelObjects: nil) else {
			fatalError("[NSMenuHeader] Can't find nib for name: `\(String(Self.self))`")
		}
		addSubview(view)
		view.translatesAutoresizingMaskIntoConstraints = false
		view.leadingAnchor.constraint(equalTo: leadingAnchor).isActive = true
		view.trailingAnchor.constraint(equalTo: trailingAnchor).isActive = true
		view.topAnchor.constraint(equalTo: topAnchor).isActive = true
		view.bottomAnchor.constraint(equalTo: bottomAnchor).isActive = true
		// The look: Silkscreen bold, lavender, upper case, on the window colour. No separators.
		mainLabel.font = PixelFont.bold.nsFont(size: 16)
		mainLabel.textColor = Palette.lavender.nsColor
		self.item?.attributedTitle = NSAttributedString(
			string: self.item?.title ?? "",
			attributes: [.font: PixelFont.bold.nsFont(size: 16), .foregroundColor: Palette.lavender.nsColor])
		layoutSubtreeIfNeeded()
	}

	override func draw(_ dirtyRect: NSRect) {
		Palette.outline.nsColor.setFill()
		dirtyRect.fill()
		super.draw(dirtyRect)
		mainLabel.textColor = Palette.lavender.nsColor
	}

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		mainLabel.stringValue = item?.title.uppercased() ?? ""
	}
}
