//
//  NSImage+Extensions.swift
//  Pock
//
//  Created by Pierluigi Galdi on 09/03/21.
//

import Foundation
import AppKit

extension NSImage.Name {
	/// Template silhouette of the buddy head: used only if a colour image fails to load.
	static let menuBarIcon = NSImage.Name("menubar-icon")
	/// Full-colour buddy head for a dark menu bar (lavender rim).
	static let menuBarIconDark = NSImage.Name("menubar-icon-dark")
	/// Full-colour buddy head for a light menu bar (deep outline).
	static let menuBarIconLight = NSImage.Name("menubar-icon-light")
	/// Dark menu bar while the menu is open.
	static let menuBarIconDarkPressed = NSImage.Name("menubar-icon-dark-pressed")
	/// Light menu bar while the menu is open.
	static let menuBarIconLightPressed = NSImage.Name("menubar-icon-light-pressed")
}

extension NSImage {
	/// Returns an NSImage snapshot of the passed view in 2x resolution.
	convenience init?(frame: NSRect, view: NSView) {
		guard let bitmapRep = view.bitmapImageRepForCachingDisplay(in: frame) else {
			return nil
		}
		self.init()
		view.cacheDisplay(in: frame, to: bitmapRep)
		addRepresentation(bitmapRep)
		bitmapRep.size = frame.size
	}
}
