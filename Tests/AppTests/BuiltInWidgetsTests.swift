//
//  BuiltInWidgetsTests.swift
//  AppTests
//

import XCTest
import PockKit
@testable import TouchbarCustomizations

final class BuiltInWidgetsTests: XCTestCase {

	private let escIdentifier = "com.garycharbel.touchbar-customizations.esc"

	override func setUp() {
		super.setUp()
		_ = makeIsolatedDefaults(for: self)
	}

	func testRegistryContainsEsc() {
		XCTAssertEqual(Array(BuiltInWidgets.all.map(\.bundleIdentifier).prefix(2)),
					   [escIdentifier, BuiltInWidgets.launcherIdentifier])
	}

	func testEscWidgetInstantiates() throws {
		let info = try XCTUnwrap(BuiltInWidgets.all.first)
		let type = try XCTUnwrap(info.principalClass as? PKWidget.Type)
		let widget = type.init()
		let button = try XCTUnwrap(widget.view as? NSButton)
		XCTAssertFalse(button.isBordered)
		XCTAssertEqual(button.title, "")
		XCTAssertEqual(try XCTUnwrap(button.image).size.height, 10)
		XCTAssertEqual(button.intrinsicContentSize, NSSize(width: 60, height: 30))
		XCTAssertEqual(button.accessibilityLabel(), "Esc")
		XCTAssertEqual(button.accessibilityLabel(), widget.customizationLabel)
		XCTAssertNotNil(button.target)
		XCTAssertNotNil(button.action)
	}

	/// The mask is drawn on whole device pixels: an even width, centred on a whole point.
	func testEscImageSitsOnThePixelGrid() throws {
		let button = try XCTUnwrap(EscWidget().view as? NSButton)
		let image = try XCTUnwrap(button.image)
		let rep = try XCTUnwrap(image.representations.first)
		XCTAssertEqual(rep.pixelsWide % 2, 0)
		XCTAssertEqual(rep.pixelsWide, Int(image.size.width) * 2)
		XCTAssertEqual((60 - image.size.width).truncatingRemainder(dividingBy: 2), 0)
	}

	func testEscButtonHighlightSwapsImage() throws {
		let button = try XCTUnwrap(EscWidget().view as? NSButton)
		button.frame = NSRect(x: 0, y: 0, width: 60, height: 30)
		XCTAssertTrue(isLavender(sampleEscLeftEdge(of: button)))
		button.isHighlighted = true
		XCTAssertTrue(isNearWhite(sampleEscLeftEdge(of: button)))
		button.isHighlighted = false
		XCTAssertTrue(isLavender(sampleEscLeftEdge(of: button)))
	}

	func testMouseDelegateIgnoresNonButtonView() throws {
		let widget = EscWidget()
		widget.view = NSView(frame: NSRect(x: 0, y: 0, width: 60, height: 30))
		let delegate = try XCTUnwrap((widget as AnyObject) as? PKScreenEdgeMouseDelegate)
		let edge = PKScreenEdgeController(window: nil)
		let host = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 30))
		let point = NSPoint(x: 10, y: 10)
		delegate.screenEdgeController(edge, mouseEnteredAtLocation: point, in: host)
		delegate.screenEdgeController(edge, mouseMovedAtLocation: point, in: host)
		delegate.screenEdgeController(edge, mouseClickAtLocation: point, in: host)
		delegate.screenEdgeController(edge, mouseExitedAtLocation: point, in: host)
	}

	/// Renders the button offscreen and reads the first opaque pixel on the middle row,
	/// which is the E's left stroke.
	private func sampleEscLeftEdge(of button: NSButton) -> NSColor? {
		guard let rep = button.bitmapImageRepForCachingDisplay(in: button.bounds) else {
			return nil
		}
		button.cacheDisplay(in: button.bounds, to: rep)
		let y = rep.pixelsHigh / 2
		for x in 0..<rep.pixelsWide {
			if let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.9 {
				return color.usingColorSpace(.sRGB)
			}
		}
		return nil
	}

	private func isNearWhite(_ color: NSColor?) -> Bool {
		guard let color, color.alphaComponent > 0.9 else {
			return false
		}
		return color.greenComponent > 0.85
	}

	private func isLavender(_ color: NSColor?) -> Bool {
		guard let color, color.alphaComponent > 0.9 else {
			return false
		}
		return color.greenComponent > 0.55 && color.greenComponent < 0.78
	}

	/// The loader has no folder-scanning path: what loads is exactly the built-in list.
	func testRegistryIgnoresWidgetsFolder() {
		XCTAssertEqual(WidgetsLoader.loadedWidgets, BuiltInWidgets.all)
		WidgetsLoader().loadInstalledWidgets { widgets in
			XCTAssertEqual(widgets, BuiltInWidgets.all)
		}
		XCTAssertEqual(WidgetsLoader.loadedWidgets, BuiltInWidgets.all)
	}

	func testDisabledWidgetIsNotLoaded() {
		Preferences[.disabledWidgets] = [escIdentifier]
		XCTAssertFalse(WidgetsLoader.loadedWidgets.map(\.bundleIdentifier).contains(escIdentifier))
		Preferences[.disabledWidgets] = [String]()
		XCTAssertEqual(WidgetsLoader.loadedWidgets, BuiltInWidgets.all)
	}


	func testDefaultOrderHasBatteryBeforeBuddy() {
		let row = BuiltInWidgets.defaultRow(registered: BuiltInWidgets.all.map(\.bundleIdentifier), disabled: [])
		let ids = row.map(\.rawValue)
		XCTAssertEqual(ids, ["esc", "launcher", "NSTouchBarItemIdentifierFlexibleSpace", "now-playing", "volume",
							 "battery", "buddy", "clock"].map { $0.hasPrefix("NSTouch") ? $0 : BuiltInWidgets.identifier($0) })
	}
}
