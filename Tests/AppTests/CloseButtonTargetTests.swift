//
//  CloseButtonTargetTests.swift
//  AppTests
//
//  The ✕ close box is hidden on the live row. These tests use plain views and never
//  touch the real Touch Bar.
//

import XCTest
@testable import TouchbarCustomizations

final class CloseButtonTargetTests: XCTestCase {

	/// An orphaned row from an earlier presentation comes first; the live row is last.
	func testPicksLiveRowOverOrphan() {
		let orphan = NSView(), live = NSView()
		let picked: NSView? = TouchBarHelper.closeButtonHostView(in: [orphan, live], isBackgroundView: { _ in true })
		XCTAssertTrue(picked === live)
	}

	func testEmptyAndNoMatchReturnNil() {
		XCTAssertNil(TouchBarHelper.closeButtonHostView(in: [NSView](), isBackgroundView: { _ in true }))
		XCTAssertNil(TouchBarHelper.closeButtonHostView(in: [NSView(), NSView()], isBackgroundView: { _ in false }))
	}

	func testSingleRowUnchanged() {
		let other = NSView(), row = NSView(), trailing = NSView()
		let picked: NSView? = TouchBarHelper.closeButtonHostView(in: [other, row, trailing], isBackgroundView: { $0 === row })
		XCTAssertTrue(picked === row)
	}

}
