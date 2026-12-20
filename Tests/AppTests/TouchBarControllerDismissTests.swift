//
//  TouchBarControllerDismissTests.swift
//  AppTests
//
//  The test host has no Touch Bar views (`NSFunctionRow._topLevelViews()` is empty),
//  which is the exact condition of the shipped crash: the empty row's Install button
//  trapped in `EmptyTouchBarController.button(at:)` on a nil `parentView`. The button is now
//  CUSTOMIZE (tag 1); the palette request goes through `onCustomize`, replaced here so no
//  test can open the real palette.
//

import XCTest
import ObjectiveC
import PockKit
@testable import TouchbarCustomizations

final class TouchBarControllerDismissTests: XCTestCase {

	private func spinRunLoop(_ seconds: TimeInterval = 0.2) {
		RunLoop.main.run(until: Date().addingTimeInterval(seconds))
	}

	/// Precondition of every test here: no Touch Bar views in this process.
	func testHostHasNoTouchBarViews() {
		XCTAssertEqual((NSFunctionRow._topLevelViews() as? [NSView])?.count ?? 0, 0)
	}

	/// Tap the empty row's button twice through its real action, with no Touch Bar.
	func testCloseButtonPathDismissesTwiceSafely() throws {
		let controller: EmptyTouchBarController = EmptyTouchBarController.load()
		let selector = NSSelectorFromString("actionButtonPressed:")
		XCTAssertTrue(controller.responds(to: selector))
		var customizeRequests = 0
		controller.onCustomize = { customizeRequests += 1 }
		let button = NSButton(title: "", target: nil, action: nil)
		button.tag = 1 // the CUSTOMIZE button: asks for the palette, then dismisses
		controller.isVisible = true
		controller.perform(selector, with: button)
		controller.perform(selector, with: button)
		spinRunLoop()
		XCTAssertEqual(customizeRequests, 2)
		XCTAssertFalse(controller.isVisible)
		XCTAssertNil(controller.edgeController)
	}

	/// Any other tag only dismisses.
	func testOtherTagOnlyDismisses() {
		let controller: EmptyTouchBarController = EmptyTouchBarController.load()
		var customizeRequests = 0
		controller.onCustomize = { customizeRequests += 1 }
		let button = NSButton(title: "", target: nil, action: nil)
		button.tag = 0
		controller.isVisible = true
		controller.perform(NSSelectorFromString("actionButtonPressed:"), with: button)
		spinRunLoop()
		XCTAssertEqual(customizeRequests, 0)
		XCTAssertFalse(controller.isVisible)
	}

	/// Loading the empty row schedules the screen-edge setup; with no Touch Bar it must not trap.
	func testEmptyRowLoadWithoutTouchBarDoesNotTrap() {
		let controller: EmptyTouchBarController = EmptyTouchBarController.load()
		spinRunLoop()
		XCTAssertNil(controller.parentView)
		XCTAssertNil(controller.edgeController)
	}

	/// Dismissing reaches the app's `TouchBarHelper.dismissFromTop:` and nothing below it:
	/// with the helper stubbed, the real system-modal call cannot run.
	func testDismissMakesNoSystemCall() throws {
		let meta: AnyClass = try XCTUnwrap(object_getClass(TouchBarHelper.self))
		let selector = NSSelectorFromString("dismissFromTop:")
		guard let method = class_getClassMethod(TouchBarHelper.self, selector) else {
			return XCTFail("TouchBarHelper has no +dismissFromTop:")
		}
		var stubCalls = 0
		let stub: @convention(block) (AnyObject, AnyObject?) -> Void = { _, _ in stubCalls += 1 }
		let original = class_replaceMethod(meta, selector, imp_implementationWithBlock(stub), method_getTypeEncoding(method))
		guard let originalImp = original else {
			return XCTFail("+dismissFromTop: had no original implementation to restore")
		}
		defer {
			class_replaceMethod(meta, selector, originalImp, method_getTypeEncoding(method))
		}
		let controller = PKTouchBarController()
		controller.touchBar = NSTouchBar()
		controller.isVisible = true
		controller.dismiss()
		XCTAssertEqual(stubCalls, 1)
		XCTAssertFalse(controller.isVisible)
	}
}
