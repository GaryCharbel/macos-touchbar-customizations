//
//  DisabledWidgetTouchBarItem.swift
//  TouchbarCustomizations
//

import AppKit

/// Stands in for a widget that is turned off. It takes no room on the row, but it keeps the
/// widget's identifier in the saved layout, so turning the widget back on restores its place.
internal final class DisabledWidgetTouchBarItem: NSCustomTouchBarItem {

	convenience init(identifier: NSTouchBarItem.Identifier, name: String) {
		self.init(identifier: identifier)
		let empty = NSView(frame: .zero)
		empty.translatesAutoresizingMaskIntoConstraints = false
		empty.widthAnchor.constraint(equalToConstant: 0).isActive = true
		empty.heightAnchor.constraint(equalToConstant: 30).isActive = true
		view = empty
		customizationLabel = "\(name) (off)"
	}

}
