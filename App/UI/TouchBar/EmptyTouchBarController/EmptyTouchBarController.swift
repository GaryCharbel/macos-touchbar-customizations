//
//  EmptyTouchBarController.swift
//  Touchbar Customizations
//
//  Created by Pierluigi Galdi on 07/05/21.
//

import Cocoa
import PockKit

internal class EmptyTouchBarController: PKTouchBarMouseController {

	internal enum State {
		case empty
	}
	
	internal var state: State = .empty
	
    // MARK: UI Elements
	@IBOutlet private weak var buddyView: PixelImageView!
	@IBOutlet private weak var messageView: NSImageView!
	@IBOutlet private weak var actionButton: NSButton!

	/// What CUSTOMIZE does: open the row's customization palette. A seam, so tests never open it.
	internal var onCustomize: () -> Void = {
		AppController.shared.openRowCustomizationPalette()
	}
	
	// MARK: Mouse Support
	private var buttonWithMouseOver: NSButton?
	private var touchBarView: NSView? {
		guard let view = PrivateAPI.topLevelTouchBarView else {
            Roger.debug("Touch Bar is not available.")
            return nil
		}
		return view
	}
	public override var parentView: NSView? {
		get {
			return touchBarView
		} set {
			super.parentView = newValue
		}
	}
	
	/// Styles the loaded row: the awake buddy, a message and a text button, on black, no boxes.
	override func didLoad() {
		super.didLoad()
		buddyView.image = Self.buddyImage()
		buddyView.pointsPerPixel = 1
		buddyView.setAccessibilityElement(true)
		buddyView.setAccessibilityLabel("empty-row.buddy.label".localized)

		// Text is PixelText at 2 pt per font pixel (a 16 pt face), 10 pt tall, centred in the 30 pt
		// item: whole-point origins, nearest-neighbour, never antialiased by AppKit.
		let message = "empty-row.message".localized
		messageView.image = PixelText.image(message.uppercased(), font: .regular, pointsPerPixel: 2, color: Palette.lavender)
		messageView.imageScaling = .scaleNone
		messageView.imageAlignment = .alignLeft
		messageView.setAccessibilityElement(true)
		messageView.setAccessibilityLabel(message)

		let title = "empty-row.customize".localized
		actionButton.title = title.uppercased()
		actionButton.image = PixelText.image(title.uppercased(), font: .regular, pointsPerPixel: 2, color: Palette.lavender)
		actionButton.alternateImage = PixelText.image(title.uppercased(), font: .regular, pointsPerPixel: 2, color: Palette.nearWhite)
		actionButton.imagePosition = .imageOnly
		actionButton.imageScaling = .scaleNone
		actionButton.isBordered = false
		actionButton.setButtonType(.momentaryChange)
		actionButton.setAccessibilityLabel("empty-row.customize.label".localized)
	}

	/// The 1x art (48x30 px), shown at one point per pixel; the layer's 2x scale uses the same
	/// pixels twice, which is what the matching @2x file holds.
	private static func buddyImage() -> CGImage? {
		guard let image = NSImage(named: "empty-row-buddy") else {
			return nil
		}
		// The catalog keeps one rep per scale: take the smallest, the 1x one.
		guard let rep = image.representations.min(by: { $0.pixelsWide < $1.pixelsWide }) else {
			return nil
		}
		let single = NSImage(size: rep.size)
		single.addRepresentation(rep)
		var rect = NSRect(origin: .zero, size: NSSize(width: rep.pixelsWide, height: rep.pixelsHigh))
		return single.cgImage(forProposedRect: &rect, context: nil, hints: nil)
	}
	
	@IBAction private func actionButtonPressed(_ button: NSButton) {
		defer {
			dismiss()
		}
		switch button.tag {
		case 1:
			onCustomize()
		default:
			return
		}
	}
	
	// MARK: Mouse stuff
	public override func screenEdgeController(_ controller: PKScreenEdgeController, mouseClickAtLocation location: NSPoint, in view: NSView) {
		guard let button = button(at: location) else {
			return
		}
		actionButtonPressed(button)
	}
	
	public override func updateCursorLocation(_ location: NSPoint?) {
		super.updateCursorLocation(location)
		buttonWithMouseOver?.isHighlighted = false
		buttonWithMouseOver = nil
		buttonWithMouseOver = button(at: location)
		buttonWithMouseOver?.isHighlighted = true
	}
	
	private func button(at location: NSPoint?) -> NSButton? {
		guard let location = location,
			  let parentView = parentView,
			  let view = parentView.subview(in: parentView, at: location, of: "NSTouchBarItemContainerView") else {
			return nil
		}
		return view.findViews(subclassOf: NSButton.self).first
	}
	
}
