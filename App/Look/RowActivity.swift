//
//  RowActivity.swift
//  Touchbar Customizations
//
//  Whether anyone can see the row. Widgets that tick or scroll stop while it is
//  inactive: hidden, locked, displays asleep or no Touch Bar.
//

import Foundation

extension Notification.Name {
	/// Posted by a `RowActivity` (as the object) each time `isActive` changes.
	static let rowActivityDidChange = Notification.Name("com.garycharbel.touchbar-customizations.rowActivityDidChange")
}

/// A plain state holder fed by `AppController.refreshRowActivity()`. Main thread only.
final class RowActivity {

	static let shared = RowActivity()

	/// Where changes are posted; observe with `object:` set to this instance.
	let notificationCenter: NotificationCenter

	/// False until the first update that clears every flag.
	private(set) var isActive = false

	init(notificationCenter: NotificationCenter = .default) {
		self.notificationCenter = notificationCenter
	}

	/// Posts `.rowActivityDidChange` once per change, nothing otherwise.
	func update(rowVisible: Bool, locked: Bool, screensAsleep: Bool, touchBarAvailable: Bool) {
		let next = rowVisible && !locked && !screensAsleep && touchBarAvailable
		guard next != isActive else {
			return
		}
		isActive = next
		notificationCenter.post(name: .rowActivityDidChange, object: self)
	}

}
