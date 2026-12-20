//
//  MenuBarIconController.swift
//  Touchbar Customizations
//
//  Owns which buddy head the menu-bar button shows. The icon is full colour (never a
//  template): the dark variant on a dark menu bar, the light one on a light bar, and the
//  pressed variant of either while the menu is open. It follows the button's own
//  appearance, which tracks the system and the wallpaper, not `NSApp.appearance`.
//  If a colour image is missing it shows the template silhouette; if that is missing too,
//  a short title. Nothing here traps.
//

import AppKit

final class MenuBarIconController {

	/// Name of the status item, for VoiceOver and the image description (icon-only control).
	static let accessibilityLabel = "Touchbar Customizations"
	/// Shown only if no icon image loads at all.
	static let fallbackTitle = "TC"

	private weak var button: NSButton?
	private let imageProvider: (NSImage.Name) -> NSImage?
	private var appearanceObservation: NSKeyValueObservation?

	/// `true` from `menuWillOpen()` to `menuDidClose()`.
	private(set) var isMenuOpen = false
	/// The image the button shows now, or `nil` when it shows the fallback title.
	private(set) var currentImageName: NSImage.Name?

	init(button: NSButton, imageProvider: @escaping (NSImage.Name) -> NSImage? = { NSImage(named: $0) }) {
		self.button = button
		self.imageProvider = imageProvider
		button.setAccessibilityLabel(Self.accessibilityLabel)
		appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
			self?.refresh()
		}
		refresh()
	}

	deinit {
		appearanceObservation?.invalidate()
	}

	func menuWillOpen() {
		isMenuOpen = true
		refresh()
	}

	func menuDidClose() {
		isMenuOpen = false
		refresh()
	}

	/// The colour image for the button's appearance and the menu state.
	private var colourImageName: NSImage.Name {
		let isDark = button?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
		switch (isDark, isMenuOpen) {
		case (true, false): return .menuBarIconDark
		case (true, true): return .menuBarIconDarkPressed
		case (false, false): return .menuBarIconLight
		case (false, true): return .menuBarIconLightPressed
		}
	}

	func refresh() {
		guard let button else { return }
		let name = colourImageName
		if let image = imageProvider(name) {
			/// Full colour: the system must not tint it.
			image.isTemplate = false
			show(image, named: name, on: button)
		} else if let template = imageProvider(.menuBarIcon) {
			/// The fallback stays a template so the system tints it for the bar.
			show(template, named: .menuBarIcon, on: button)
		} else {
			currentImageName = nil
			button.image = nil
			button.title = Self.fallbackTitle
		}
	}

	private func show(_ image: NSImage, named name: NSImage.Name, on button: NSButton) {
		image.accessibilityDescription = Self.accessibilityLabel
		currentImageName = name
		button.title = ""
		if button.image !== image {
			button.image = image
		}
	}
}
