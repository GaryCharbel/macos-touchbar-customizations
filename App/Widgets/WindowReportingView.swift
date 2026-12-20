//
//  WindowReportingView.swift
//  Touchbar Customizations
//
//  A widget's own view that reports when it enters or leaves a window, so a widget
//  that ticks or animates runs only while it is on the row. Customize creates (and the
//  row caches) every allowed widget, and one removed from the row stays alive.
//

import AppKit

final class WindowReportingView: NSView {

	var windowDidChange: (() -> Void)?

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		windowDidChange?()
	}

}
