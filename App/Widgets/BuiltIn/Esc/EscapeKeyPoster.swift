//
//  EscapeKeyPoster.swift
//  Touchbar Customizations
//
//  Sends the Escape key as a synthesised keyboard event (CGEvent, public API).
//  macOS gates posting behind Privacy & Security > Accessibility: access is checked on
//  every press, so a fresh grant works without a relaunch, and asked for at most once.
//

import CoreGraphics

/// The seam between the Esc widget and the system event stream.
protocol EventPosting {
	func preflight() -> Bool
	func requestAccess()
	func post(keyCode: CGKeyCode, keyDown: Bool)
}

/// Posts real events at the HID level, so the frontmost app gets them as if typed.
struct LiveEventPoster: EventPosting {

	func preflight() -> Bool {
		return CGPreflightPostEventAccess()
	}

	func requestAccess() {
		_ = CGRequestPostEventAccess()
	}

	func post(keyCode: CGKeyCode, keyDown: Bool) {
		let source = CGEventSource(stateID: .hidSystemState)
		CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown)?.post(tap: .cghidEventTap)
	}

}

/// Used under XCTest: no access, no prompt, no event.
struct InertEventPoster: EventPosting {
	func preflight() -> Bool { return false }
	func requestAccess() {}
	func post(keyCode: CGKeyCode, keyDown: Bool) {}
}

final class EscapeKeyPoster {

	static let escapeKeyCode: CGKeyCode = 0x35

	static let defaultPoster: EventPosting = AppDelegate.isRunningTests ? InertEventPoster() : LiveEventPoster()

	private let poster: EventPosting
	private var hasRequestedAccess = false

	init(poster: EventPosting = EscapeKeyPoster.defaultPoster) {
		self.poster = poster
	}

	func send() {
		guard poster.preflight() else {
			if hasRequestedAccess == false {
				hasRequestedAccess = true
				poster.requestAccess()
			}
			return
		}
		poster.post(keyCode: EscapeKeyPoster.escapeKeyCode, keyDown: true)
		poster.post(keyCode: EscapeKeyPoster.escapeKeyCode, keyDown: false)
	}

}
