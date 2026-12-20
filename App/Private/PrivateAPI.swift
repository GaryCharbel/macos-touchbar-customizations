//
//  PrivateAPI.swift
//  TouchbarCustomizations
//
//  Thin wrappers around the private AppKit calls the rest of the app needs, so
//  every private call stays in App/Private (private API is allowed only
//  there). Behaviour is the same as calling the private API directly; nothing
//  here traps when the Touch Bar is unavailable.
//

import AppKit

enum PrivateAPI {

	/// The process's top-level Touch Bar view (the last one), or `nil` when the
	/// Touch Bar is unavailable.
	static var topLevelTouchBarView: NSView? {
		guard let views = NSFunctionRow._topLevelViews() as? [NSView] else {
			return nil
		}
		return views.last
	}

	/// Where system-modal presents, dismisses and presentation-mode writes go. The real one talks
	/// to the Touch Bar server; under XCTest the default does nothing.
	static var presenter: SystemModalPresenting = AppDelegate.isRunningTests ? InertSystemModalPresenter() : SystemModalPresenter()

	/// Presents `touchBar` as the system-modal Touch Bar.
	static func presentSystemModal(_ touchBar: NSTouchBar?, placement: Int64, systemTrayItemIdentifier: NSTouchBarItem.Identifier?) {
		presenter.present(touchBar, placement: placement, systemTrayItemIdentifier: systemTrayItemIdentifier)
	}

	/// DFRFoundation's status word (bit 0x4: Touch Bar idle-dimmed), or `nil` when the
	/// framework or symbol is unavailable.
	static var touchBarStatus: UInt32? {
		guard let handle = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW),
			  let symbol = dlsym(handle, "DFRGetStatus") else {
			return nil
		}
		typealias StatusFunction = @convention(c) () -> UInt32
		return unsafeBitCast(symbol, to: StatusFunction.self)()
	}

	/// The view the customization palette shows for a widget item.
	static func customizationPaletteView(for item: PKWidgetTouchBarItem) -> NSView {
		return item.viewForCustomizationPalette()
	}

	/// Opens or closes the system's Control Strip customization palette.
	static func toggleControlStripPalette() {
		NSApp.toggleTouchBarControlStripCustomizationPalette(nil)
	}

	/// Sets whether a menu item's custom view handles events itself.
	static func setMenuItemViewHandlesEvents(_ item: NSMenuItem?, _ handlesEvents: Bool) {
		item?._setViewHandlesEvents(handlesEvents)
	}
}
