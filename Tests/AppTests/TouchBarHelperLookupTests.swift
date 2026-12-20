//
//  TouchBarHelperLookupTests.swift
//  AppTests
//
//  PockKit's controllers present, dismiss and minimize the row through the app's
//  `TouchBarHelper`. After the rename that lookup failed silently, so the row
//  could no longer be hidden. These tests record which helper methods PockKit reaches.
//

import XCTest
import ObjectiveC
import PockKit
@testable import TouchbarCustomizations

final class TouchBarHelperLookupTests: XCTestCase {

	private var calls: [String] = []
	private var originals: [(Selector, IMP)] = []

	override func setUp() {
		super.setUp()
		let meta: AnyClass = object_getClass(TouchBarHelper.self)!
		for name in ["presentOnTop:", "dismissFromTop:", "minimizeFromTop:", "hideCloseButtonIfNeeded"] {
			let selector = NSSelectorFromString(name)
			guard let method = class_getClassMethod(TouchBarHelper.self, selector) else {
				XCTFail("TouchBarHelper has no +\(name)")
				continue
			}
			// The block's arguments must match the selector: self, then one per colon.
			let block: Any
			if name.hasSuffix(":") {
				let oneArgument: @convention(block) (AnyObject, AnyObject?) -> Void = { [weak self] _, _ in
					self?.calls.append(name)
				}
				block = oneArgument
			} else {
				let noArgument: @convention(block) (AnyObject) -> Void = { [weak self] _ in
					self?.calls.append(name)
				}
				block = noArgument
			}
			let original = class_replaceMethod(meta, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
			if let original = original {
				originals.append((selector, original))
			}
		}
	}

	override func tearDown() {
		let meta: AnyClass = object_getClass(TouchBarHelper.self)!
		for (selector, imp) in originals {
			if let method = class_getClassMethod(TouchBarHelper.self, selector) {
				class_replaceMethod(meta, selector, imp, method_getTypeEncoding(method))
			}
		}
		originals = []
		calls = []
		super.tearDown()
	}

	func testPresentAndDismissReachTheAppTouchBarHelper() {
		let controller = PKTouchBarController()
		controller.touchBar = NSTouchBar()
		controller.present()
		XCTAssertEqual(calls, ["presentOnTop:", "hideCloseButtonIfNeeded"])
		calls = []
		controller.touchBar = NSTouchBar()
		controller.dismiss()
		XCTAssertEqual(calls, ["dismissFromTop:"])
	}

	func testMinimizeReachesTheAppTouchBarHelper() {
		let controller = PKTouchBarController()
		controller.touchBar = NSTouchBar()
		controller.isVisible = true
		controller.minimize()
		XCTAssertEqual(calls, ["minimizeFromTop:"])
	}
}

final class TouchBarHelperNameTests: XCTestCase {
	/// PockKit resolves the helper by this name; it must be the app's class.
	func testPockKitResolvesTheAppTouchBarHelper() {
		XCTAssertTrue(NSClassFromString(PKTouchBarController.touchBarHelperClassName) === TouchBarHelper.self)
	}
}
