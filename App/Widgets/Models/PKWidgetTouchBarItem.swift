//
//  PKWidgetTouchBarItem.swift
//  Pock
//
//  Created by Pierluigi Galdi on 11/03/21.
//

import AppKit
import PockKit
import TinyConstraints

internal class PKWidgetTouchBarItem: NSCustomTouchBarItem {
	
	/// Data
	internal private(set) var widget: PKWidget?
	
	/// Overrides
	override var customizationLabel: String! {
		get {
			return widget?.customizationLabel
		}
		set {
			widget?.customizationLabel = newValue
		}
	}
	
	/// Initialiser
	convenience init?(widget: PKWidgetInfo) {
		guard let clss = widget.principalClass as? PKWidget.Type else {
			return nil
		}
		self.init(identifier: NSTouchBarItem.Identifier(widget.bundleIdentifier))
		self.widget = clss.init()
		viewController = PKWidgetViewController(item: self)
		visibilityPriority = widget.visibilityPriority
	}
	
	deinit {
		Roger.debug("[\(identifier.rawValue)][item] - deinit")
		widget = nil
	}
	
	private var defaultSnapshotView: NSView {
		return Self.defaultSnapshotView(
			title: widget?.customizationLabel ?? "general.unknown".localized,
			icon: NSImage(named: .menuBarIcon)
		)
	}

	/// The customization snapshot used when a widget's view cannot be drawn: the icon (if it
	/// loads) and the widget's name. A missing icon leaves out the image view.
	static func defaultSnapshotView(title: String, icon: NSImage?) -> NSView {
		let label = NSTextField(string: title)
		label.font = NSFont.systemFont(ofSize: 9, weight: .semibold)
		label.textColor = .white
		label.sizeToFit()
		label.width(label.bounds.width)
		var views: [NSView] = [label]
		if let icon {
			let image = NSImageView(image: icon)
			image.imageScaling = .scaleProportionallyDown
			views.insert(image, at: 0)
		}
		let stackView = NSStackView(views: views)
		stackView.orientation = .horizontal
		stackView.alignment = .centerY
		stackView.distribution = .fill
		stackView.spacing = 0
		stackView.height(30)
		return stackView
	}
	
	var snapshotView: NSView {
		widget?.prepareForCustomization?()
		if let customImage = widget?.imageForCustomization {
			return NSImageView(image: customImage)
		}
		let width = view.frame.width == 0 ? view.fittingSize.width : view.frame.width
		let frame = NSRect(x: 0, y: 0, width: width, height: 30)
		guard let button = view as? NSButton else {
			guard let image = NSImage(frame: frame, view: view) else {
				return defaultSnapshotView
			}
			return NSImageView(image: image)
		}
		/// Special setup for NSButtons
		let previousButtonStyle = button.bezelStyle
		button.bezelStyle = .roundRect
		button.subviews.filter({ $0.description.contains("NSButtonBezelView") }).forEach({
			$0.alphaValue = 0
		})
		defer {
			button.subviews.filter({ $0.description.contains("NSButtonBezelView") }).forEach({
				$0.alphaValue = 1
			})
			button.bezelStyle = previousButtonStyle
		}
		guard let image = NSImage(frame: frame, view: button) else {
			return defaultSnapshotView
		}
		// Touchbar Customizations: drawn as on the row, with no grey rounded box behind
		// (the look has no boxes, the palette included).
		return NSImageView(image: image)
	}

}
