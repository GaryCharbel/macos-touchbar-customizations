//
//  PKWidgetTouchBarItem+CustomizationPalette.swift
//  TouchbarCustomizations
//
//  These two methods override private NSTouchBarItem calls declared in
//  ApplePrivate.h, so they live in App/Private (private API is allowed only there).
//

import AppKit
import PockKit

extension PKWidgetTouchBarItem {

	override func viewForCustomizationPalette() -> NSView {
		Roger.info("[\(identifier)] - Snapshotting view for customization palette...")
		return snapshotView
	}

	override func viewForCustomizationPreview() -> NSView {
		Roger.info("[\(identifier)] - Snapshotting view for customization preview...")
		return snapshotView
	}

}
