//
//  AXReading.swift
//  Touchbar Customizations
//
//  The Accessibility seam for the Discord widget: read the buttons Discord puts on
//  the Touch Bar, observe them change, press one. Public ApplicationServices API;
//  `AXFunctionRowTopLevelElement` is an undocumented role string read through public
//  calls. Nothing here reads Discord's files, windows or tokens.
//

import ApplicationServices
import Combine
import Foundation

/// One function-row button: its exact `AXDescription` and the element to press.
struct AXButtonRef {
	let description: String
	let element: AnyObject
}

protocol AXReading {
	/// Whether the app holds the Accessibility permission. Never prompts.
	func isTrusted() -> Bool
	/// Every `AXButton` in the process's function row, in order. Empty when there is no
	/// row or it can't be read. Safe to call off the main thread.
	func functionRowButtons(pid: pid_t) -> [AXButtonRef]
	/// Calls `onChange` on the main thread, with the notification's name, when a button or
	/// checkbox of the process changes or any of its elements is destroyed. Nil when the
	/// observer can't be created. Cancel to remove it.
	func observe(pid: pid_t, _ onChange: @escaping (String) -> Void) -> AnyCancellable?
	/// Re-reads the element's description right before pressing and sends `AXPress` only
	/// when it still equals `button.description`. True when Accessibility accepted it.
	func press(_ button: AXButtonRef) -> Bool
}

final class LiveAXReader: AXReading {

	/// The app's reader; under XCTest an inert one, so tests never reach Accessibility.
	static func makeDefault() -> AXReading {
		return AppDelegate.isRunningTests ? InertAXReader() : LiveAXReader()
	}

	/// How long one AX call to Discord may block before it gives up.
	static let messagingTimeout: Float = 0.25

	static let functionRowRole = "AXFunctionRowTopLevelElement"

	/// The notifications that fire when Discord's buttons change (research, 2026-12-19:
	/// `AXTitleChanged` on `AXButton`, `AXValueChanged` on `AXCheckBox`).
	static let notifications: [String] = [
		kAXTitleChangedNotification,
		kAXValueChangedNotification,
		"AXDescriptionChanged",
		kAXCreatedNotification,
		kAXUIElementDestroyedNotification
	]

	/// Discord posts an `AXValueChanged` on an `AXStaticText` about once a second during a
	/// call (its timer); only buttons and checkboxes are worth a re-read. A destroyed
	/// element has no role left to read, and a call ending destroys the buttons, so every
	/// destroy is forwarded (the re-read is coalesced).
	static func forwardsNotification(_ name: String, role: String?) -> Bool {
		if name == kAXUIElementDestroyedNotification {
			return true
		}
		return role == kAXButtonRole || role == kAXCheckBoxRole
	}

	func isTrusted() -> Bool {
		return AXIsProcessTrusted()
	}

	func functionRowButtons(pid: pid_t) -> [AXButtonRef] {
		let app = AXUIElementCreateApplication(pid)
		AXUIElementSetMessagingTimeout(app, Self.messagingTimeout)
		var buttons: [AXButtonRef] = []
		// Every element gets the timeout before it is asked anything.
		for child in Self.elements(app, kAXChildrenAttribute)
		where Self.string(child, kAXRoleAttribute) == Self.functionRowRole {
			for item in Self.elements(child, kAXChildrenAttribute)
			where Self.string(item, kAXRoleAttribute) == kAXButtonRole {
				buttons.append(AXButtonRef(description: Self.string(item, kAXDescriptionAttribute) ?? "",
										   element: item))
			}
		}
		return buttons
	}

	func observe(pid: pid_t, _ onChange: @escaping (String) -> Void) -> AnyCancellable? {
		var created: AXObserver?
		let callback: AXObserverCallback = { _, element, notification, refcon in
			guard let refcon else {
				return
			}
			let box = Unmanaged<ObserverBox>.fromOpaque(refcon).takeUnretainedValue()
			let name = notification as String
			// Runs on the main thread: the role read is bounded by the timeout, and a
			// destroyed element is never asked.
			var role: String?
			if name != kAXUIElementDestroyedNotification {
				AXUIElementSetMessagingTimeout(element, LiveAXReader.messagingTimeout)
				role = LiveAXReader.string(element, kAXRoleAttribute)
			}
			guard LiveAXReader.forwardsNotification(name, role: role) else {
				return
			}
			box.onChange(name)
		}
		guard AXObserverCreate(pid, callback, &created) == .success, let observer = created else {
			return nil
		}
		let app = AXUIElementCreateApplication(pid)
		AXUIElementSetMessagingTimeout(app, Self.messagingTimeout)
		let box = ObserverBox(onChange)
		let refcon = Unmanaged.passUnretained(box).toOpaque()
		let registered = Self.notifications.filter { name in
			AXObserverAddNotification(observer, app, name as CFString, refcon) == .success
		}
		// Nothing registered: no observer, so the fallback poll tries again later.
		guard !registered.isEmpty else {
			return nil
		}
		let source = AXObserverGetRunLoopSource(observer)
		CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
		return AnyCancellable {
			for name in registered {
				_ = AXObserverRemoveNotification(observer, app, name as CFString)
			}
			CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
			// Keeps the box alive until the observer is gone.
			withExtendedLifetime(box) {}
		}
	}

	func press(_ button: AXButtonRef) -> Bool {
		guard CFGetTypeID(button.element) == AXUIElementGetTypeID() else {
			return false
		}
		let element = unsafeBitCast(button.element, to: AXUIElement.self)
		AXUIElementSetMessagingTimeout(element, Self.messagingTimeout)
		guard Self.string(element, kAXDescriptionAttribute) == button.description else {
			return false
		}
		return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
	}

	// MARK: Attribute helpers

	private static func string(_ element: AXUIElement, _ name: String) -> String? {
		var value: AnyObject?
		guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
			return nil
		}
		return value as? String
	}

	private static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
		var value: AnyObject?
		guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
			  let array = value as? [AnyObject] else {
			return []
		}
		return array.compactMap { item in
			guard CFGetTypeID(item) == AXUIElementGetTypeID() else {
				return nil
			}
			let element = unsafeBitCast(item, to: AXUIElement.self)
			AXUIElementSetMessagingTimeout(element, messagingTimeout)
			return element
		}
	}

}

/// Holds an observer's closure for the C callback.
private final class ObserverBox {
	let onChange: (String) -> Void
	init(_ onChange: @escaping (String) -> Void) {
		self.onChange = onChange
	}
}

/// Under XCTest: no permission, nothing read, nothing pressed.
final class InertAXReader: AXReading {
	func isTrusted() -> Bool { false }
	func functionRowButtons(pid: pid_t) -> [AXButtonRef] { [] }
	func observe(pid: pid_t, _ onChange: @escaping (String) -> Void) -> AnyCancellable? { nil }
	func press(_ button: AXButtonRef) -> Bool { false }
}
