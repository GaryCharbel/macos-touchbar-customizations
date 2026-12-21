//
//  SystemModalPresenter.swift
//  TouchbarCustomizations
//
//  The calls that put the row on, or take it off, the real Touch Bar (system-modal
//  present, dismiss, minimize, and the presentation-mode write). Everything above this
//  file goes through `PrivateAPI.presenter`, so tests can swap in a recorder and never
//  reach the real bar. Private API stays in App/Private.
//

import AppKit

protocol SystemModalPresenting: AnyObject {
	func present(_ touchBar: NSTouchBar?, placement: Int64, systemTrayItemIdentifier: NSTouchBarItem.Identifier?)
	func dismiss(_ touchBar: NSTouchBar?)
	func minimize(_ touchBar: NSTouchBar?)
	@discardableResult
	func setPresentationMode(to mode: PresentationMode) -> Bool
	/// The system's current mode (`.undefined` when it is not read, as under XCTest).
	var currentPresentationMode: PresentationMode { get }
}

/// The real thing: talks to the Touch Bar server.
final class SystemModalPresenter: SystemModalPresenting {
	func present(_ touchBar: NSTouchBar?, placement: Int64, systemTrayItemIdentifier: NSTouchBarItem.Identifier?) {
		if #available (macOS 10.14, *) {
			NSTouchBar.presentSystemModalTouchBar(touchBar, placement: placement, systemTrayItemIdentifier: systemTrayItemIdentifier)
		} else {
			NSTouchBar.presentSystemModalFunctionBar(touchBar, placement: placement, systemTrayItemIdentifier: systemTrayItemIdentifier)
		}
	}

	func dismiss(_ touchBar: NSTouchBar?) {
		guard let touchBar = touchBar else {
			return
		}
		if #available (macOS 10.14, *) {
			NSTouchBar.dismissSystemModalTouchBar(touchBar)
		} else {
			NSTouchBar.dismissSystemModalFunctionBar(touchBar)
		}
	}

	func minimize(_ touchBar: NSTouchBar?) {
		guard let touchBar = touchBar else {
			return
		}
		if #available (macOS 10.14, *) {
			NSTouchBar.minimizeSystemModalTouchBar(touchBar)
		} else {
			NSTouchBar.minimizeSystemModalFunctionBar(touchBar)
		}
	}

	func setPresentationMode(to mode: PresentationMode) -> Bool {
		return TouchBarHelper.writePresentationMode(to: mode)
	}

	var currentPresentationMode: PresentationMode {
		return TouchBarHelper.currentPresentationMode
	}
}

/// Used under XCTest unless a test installs its own: does nothing, so no test can reach the real bar.
final class InertSystemModalPresenter: SystemModalPresenting {
	func present(_ touchBar: NSTouchBar?, placement: Int64, systemTrayItemIdentifier: NSTouchBarItem.Identifier?) {}
	func dismiss(_ touchBar: NSTouchBar?) {}
	func minimize(_ touchBar: NSTouchBar?) {}
	func setPresentationMode(to mode: PresentationMode) -> Bool { return false }
	var currentPresentationMode: PresentationMode { return .undefined }
}

/// Whether the row may be presented now. DFRFoundation's status word has bit 0x4 set while the
/// Touch Bar is idle-dimmed; presenting then shows the row alone, without the Control Strip (#15).
enum TouchBarPresentationGate {
	static let dimmedBit: UInt32 = 0x4

	/// `nil` (status unreadable) keeps the old behaviour: present.
	static func canPresent(dfrStatus: UInt32?) -> Bool {
		guard let status = dfrStatus else {
			return true
		}
		return status & dimmedBit == 0
	}
}
