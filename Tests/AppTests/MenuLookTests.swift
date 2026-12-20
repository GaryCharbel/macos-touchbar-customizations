//
//  MenuLookTests.swift
//  AppTests
//
//  The menu-bar menu in the pixel look. The menu is built (not shown) from the host's
//  AppDelegate; nothing here opens a window or touches the Touch Bar.
//

import XCTest
import CoreText
@testable import TouchbarCustomizations

final class MenuLookTests: XCTestCase {

	private func makeMenu() throws -> NSMenu {
		let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
		if delegate.mainBarMenu.numberOfItems == 0 {
			delegate.setupMainBarMenuItems()
		}
		return delegate.mainBarMenu
	}

	private func flatten(_ menu: NSMenu) -> [NSMenuItem] {
		menu.items.flatMap { item -> [NSMenuItem] in
			[item] + (item.submenu.map { flatten($0) } ?? [])
		}
	}

	private func hasGlyphs(_ text: String, font: NSFont) -> Bool {
		var chars = Array(text.utf16)
		var glyphs = [CGGlyph](repeating: 0, count: chars.count)
		return CTFontGetGlyphsForCharacters(font as CTFont, &chars, &glyphs, chars.count)
	}

	func testHeadersUseSilkscreen() throws {
		let headers = flatten(try makeMenu()).compactMap { $0.view as? NSMenuHeader }
		XCTAssertGreaterThanOrEqual(headers.count, 5)
		for header in headers {
			XCTAssertEqual(header.mainLabel.font?.familyName, "Silkscreen", header.item?.title ?? "")
			XCTAssertEqual(header.mainLabel.font?.pointSize, 16)
			XCTAssertEqual(header.mainLabel.textColor, Palette.lavender.nsColor)
			XCTAssertEqual(header.item?.title, header.item?.title.uppercased())
		}
	}

	func testItemTitlesUseSilkscreen() throws {
		let items = flatten(try makeMenu()).filter { $0.view is NSMenuItemCustomView }
		XCTAssertGreaterThanOrEqual(items.count, 8)
		for item in items {
			let view = try XCTUnwrap(item.view as? NSMenuItemCustomView)
			XCTAssertEqual(view.mainLabel.font?.familyName, "Silkscreen", item.title)
			XCTAssertEqual(view.mainLabel.font?.pointSize, 16)
			XCTAssertEqual(view.mainLabel.textColor, Palette.nearWhite.nsColor)
			let attributes = item.attributedTitle?.attributes(at: 0, effectiveRange: nil)
			XCTAssertEqual((attributes?[.font] as? NSFont)?.familyName, "Silkscreen", item.title)
			XCTAssertEqual(attributes?[.foregroundColor] as? NSColor, Palette.nearWhite.nsColor)
		}
	}

	/// The menu and its submenus are always dark, so their material matches the dark item
	/// fill in light mode too and no lighter rim reads as a border.
	func testMenusAreAlwaysDark() throws {
		let menu = try makeMenu()
		let menus = [menu] + flatten(menu).compactMap(\.submenu)
		XCTAssertGreaterThanOrEqual(menus.count, 2)
		for menu in menus {
			XCTAssertEqual(menu.appearance?.name, .darkAqua, menu.title)
		}
	}

	func testAllItemsStillPresent() throws {
		// AppKit gives every submenu item its own `submenuAction:`; it is not one of ours.
		let actions = Set(flatten(try makeMenu()).compactMap { $0.action.map(NSStringFromSelector) })
			.subtracting(["submenuAction:"])
		// The selectors before this task, including the three that lived in the Debug... submenu.
		let before: Set<String> = [
			"openAboutPanel", "openPreferences", "openWidgetsManager", "openCustomizationPalette:",
			"selectAdvancedSectionItem:", "terminate:",
			"reloadWidgets", "toggleTouchBarVisibility", "relaunch",
		]
		let moved: Set<String> = ["reloadWidgets", "toggleTouchBarVisibility", "relaunch"]
		// The only new selector: the alternate that opens the debug console.
		let added: Set<String> = ["showDebugConsole"]
		XCTAssertEqual(actions, before.subtracting(moved).union(added))
	}

	func testAdvancedRenamedRow() throws {
		let menu = try makeMenu()
		let headers = menu.items.filter { $0.view is NSMenuHeader }.map(\.title)
		XCTAssertFalse(headers.contains { $0.uppercased() == "ADVANCED" })
		// "ROW" shows once: the submenu item, without a header of the same name above it.
		let visibleRow = menu.items.filter { !$0.isAlternate && $0.title.uppercased() == "ROW" }
		XCTAssertEqual(visibleRow.count, 1, "\(menu.items.map(\.title))")
		let row = try XCTUnwrap(menu.items.first { $0.submenu != nil })
		XCTAssertEqual(row.title, "ROW")
		let titles = try XCTUnwrap(row.submenu).items.map(\.title)
		XCTAssertTrue(titles.contains("Reload Touchbar Customizations…"), "\(titles)")
		XCTAssertTrue(titles.contains("Relaunch Touchbar Customizations…"), "\(titles)")
		let console = try XCTUnwrap(row.submenu?.items.first { $0.title == "Show debug console…" })
		XCTAssertFalse(console.isAlternate)
		XCTAssertFalse(console.isHidden)
	}

	func testDebugOnlyWithOption() throws {
		let menu = try makeMenu()
		let all = flatten(menu)
		for item in all where !item.isAlternate {
			XCTAssertFalse(item.title.uppercased().hasPrefix("DEBUG"), "visible item titled \(item.title)")
		}
		let alternates = menu.items.filter { $0.isAlternate }
		XCTAssertEqual(alternates.count, 1)
		let console = try XCTUnwrap(alternates.first)
		XCTAssertEqual(console.action, NSSelectorFromString("showDebugConsole"))
		XCTAssertEqual(console.keyEquivalentModifierMask, .option)
		XCTAssertEqual(console.title, "Debug console…")
		let rowIndex = try XCTUnwrap(menu.items.firstIndex { $0.submenu != nil })
		XCTAssertEqual(menu.items.firstIndex(of: console), rowIndex + 1, "the alternate sits directly after Row")
	}

	func testHighlightedItemIsBoldNearWhiteWithArrow() throws {
		let item = try XCTUnwrap(flatten(try makeMenu()).first { $0.view is NSMenuItemCustomView && $0.submenu == nil })
		let view = try XCTUnwrap(item.view as? NSMenuItemCustomView)
		view.applyHighlight(true)
		XCTAssertEqual(view.mainLabel.font?.familyName, "Silkscreen")
		XCTAssertTrue(view.mainLabel.font?.fontName.contains("Bold") == true, view.mainLabel.font?.fontName ?? "")
		XCTAssertEqual(view.mainLabel.textColor, Palette.nearWhite.nsColor)
		XCTAssertEqual(NSMenuItemCustomView.marker, PixelMask.selectionMarker)
		view.applyHighlight(false)
		XCTAssertFalse(view.mainLabel.font?.fontName.contains("Bold") == true)
		// The menu is wide enough for the bold title, so highlighting never clips it.
		let bold = NSAttributedString(string: item.title, attributes: [.font: PixelFont.bold.nsFont(size: 16)]).size().width
		XCTAssertGreaterThanOrEqual(view.intrinsicContentSize.width, 9 + 4 + ceil(bold) + 7 + 4)
	}

	func testKeyGlyphsAreNotSilkscreenText() throws {
		let silkscreen = PixelFont.regular.nsFont(size: 16)
		for item in flatten(try makeMenu()) {
			// Whatever Silkscreen draws must exist in the font: no fallback runs.
			if item.view is NSMenuHeader || item.view is NSMenuItemCustomView {
				XCTAssertTrue(hasGlyphs(item.title, font: silkscreen), "Silkscreen lacks a glyph in \(item.title)")
			}
			if let view = item.view as? NSMenuItemCustomView {
				// ⌘ ⌃ ⌥ come from the system face (Silkscreen has none of them).
				XCTAssertNotEqual(view.keyModifier.font?.familyName, "Silkscreen")
				XCTAssertFalse(hasGlyphs("⌘", font: silkscreen))
			}
		}
	}

	/// Pins `view` to `width`, lays it out and checks the label is whole inside it.
	private func assertFits(_ label: NSTextField, in view: NSView, width: CGFloat, _ name: String, file: StaticString = #filePath, line: UInt = #line) {
		let pin = view.widthAnchor.constraint(equalToConstant: width)
		pin.isActive = true
		view.layoutSubtreeIfNeeded()
		let text = label.attributedStringValue.size()
		XCTAssertGreaterThan(label.frame.width, 0, name, file: file, line: line)
		XCTAssertGreaterThanOrEqual(label.frame.width + 0.5, ceil(text.width), "\(name) is clipped horizontally", file: file, line: line)
		XCTAssertGreaterThanOrEqual(label.frame.height + 0.5, ceil(text.height), "\(name) is clipped vertically", file: file, line: line)
		XCTAssertGreaterThanOrEqual(label.frame.minY, -0.5, name, file: file, line: line)
		XCTAssertLessThanOrEqual(label.frame.maxY, view.bounds.height + 0.5, name, file: file, line: line)
		XCTAssertLessThanOrEqual(label.frame.maxX, view.bounds.width + 0.5, name, file: file, line: line)
		pin.isActive = false
	}

	func testHeaderTextFitsItsView() throws {
		let headers = flatten(try makeMenu()).compactMap { $0.view as? NSMenuHeader }
		XCTAssertGreaterThanOrEqual(headers.count, 5)
		for header in headers {
			assertFits(header.mainLabel, in: header, width: 420, header.item?.title ?? "header")
		}
	}

	/// The item's own width (what drives the menu width) must cover the whole title and the key hints.
	func testItemTitlesAreNotClippedAtTheirViewWidth() throws {
		let items = flatten(try makeMenu()).filter { $0.view is NSMenuItemCustomView }
		XCTAssertGreaterThanOrEqual(items.count, 8)
		for item in items {
			let view = try XCTUnwrap(item.view as? NSMenuItemCustomView)
			let width = view.intrinsicContentSize.width
			let title = ceil(PixelFont.regular.nsFont(size: 16).pointSize > 0 ? NSAttributedString(string: item.title, attributes: [.font: PixelFont.regular.nsFont(size: 16)]).size().width : 0)
			XCTAssertGreaterThanOrEqual(width, title + 16, "\(item.title): the view is narrower than its title")
			assertFits(view.mainLabel, in: view, width: width, item.title)
		}
	}
}
