//
//  WidgetToggles.swift
//  Touchbar Customizations
//
//  Turns a built-in widget on or off. A widget that is off keeps its place in the row
//  (`DisabledWidgetTouchBarItem`), so turning it back on puts it where it was.
//

import Foundation

enum WidgetToggles {

	static func isEnabled(_ identifier: String) -> Bool {
		let disabled: [String] = Preferences[.disabledWidgets]
		return !disabled.contains(identifier)
	}

	/// Writes `Preferences[.disabledWidgets]` (no duplicates) and asks for a row reload,
	/// once, only when the value really changes.
	static func setEnabled(_ identifier: String, _ enabled: Bool) {
		let disabled: [String] = Preferences[.disabledWidgets]
		let updated: [String]
		if enabled {
			updated = disabled.filter { $0 != identifier }
		} else if disabled.contains(identifier) {
			return
		} else {
			updated = disabled + [identifier]
		}
		guard updated != disabled else {
			return
		}
		Preferences[.disabledWidgets] = updated
		NotificationCenter.default.post(name: .shouldReloadRow, object: nil)
	}
}
