//
//  EscWidget.swift
//  Esc
//
//  Created by Pierluigi Galdi on 06/01/2020.
//  Copyright © 2020 Pierluigi Galdi. All rights reserved.
//
//  Adapted from pock/esc-widget@811ccdf (MIT).
//

import Foundation
import AppKit
import PockKit

/// Esc in the pixel look: lavender Silkscreen caps, near-white while pressed, no key cap behind.
final class EscButton: NSButton {

	static let size = NSSize(width: 60, height: 30)

	init(label: String) {
		super.init(frame: NSRect(origin: .zero, size: EscButton.size))
		title = ""
		isBordered = false
		bezelStyle = .regularSquare
		setButtonType(.momentaryChange)
		// NSButton has no imageAlignment: .imageOnly centres the image in the bounds.
		imagePosition = .imageOnly
		imageScaling = .scaleNone
		image = PixelText.image("ESC", font: .regular, pointsPerPixel: 2, color: Palette.lavender)
		alternateImage = PixelText.image("ESC", font: .regular, pointsPerPixel: 2, color: Palette.nearWhite)
		setAccessibilityLabel(label)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	override var intrinsicContentSize: NSSize {
		return EscButton.size
	}

}

class EscWidget: PKWidget {
    static let identifier: String = "com.garycharbel.touchbar-customizations.esc"
    static let label: String = "Esc"
    var customizationLabel: String = EscWidget.label
    var view: NSView!

    /// One poster for the whole launch, so access is requested at most once.
    private static let key = EscapeKeyPoster()

    required init() {
        let button = EscButton(label: EscWidget.label)
        button.target = self
        button.action = #selector(tap)
        self.view = button
    }

    @objc private func tap() {
        EscWidget.key.send()
    }

}

extension EscWidget: PKScreenEdgeMouseDelegate {

	private var button: NSButton? {
		return view as? NSButton
	}

	private func shouldHighlight(_ button: NSButton, for location: NSPoint, in view: NSView) -> Bool {
		return button.convert(button.bounds, to: view).contains(location)
	}

	func screenEdgeController(_ controller: PKScreenEdgeController, mouseEnteredAtLocation location: NSPoint, in view: NSView) {
		guard let button else { return }
		button.isHighlighted = shouldHighlight(button, for: location, in: view)
	}

	func screenEdgeController(_ controller: PKScreenEdgeController, mouseMovedAtLocation location: NSPoint, in view: NSView) {
		guard let button else { return }
		button.isHighlighted = shouldHighlight(button, for: location, in: view)
	}

	func screenEdgeController(_ controller: PKScreenEdgeController, mouseClickAtLocation location: NSPoint, in view: NSView) {
		guard let button else { return }
		button.isHighlighted = shouldHighlight(button, for: location, in: view)
		if button.isHighlighted {
			tap()
		}
	}

	func screenEdgeController(_ controller: PKScreenEdgeController, mouseExitedAtLocation location: NSPoint, in view: NSView) {
		guard let button else { return }
		button.isHighlighted = false
	}

}
