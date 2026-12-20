//
//  IconTests.swift
//  AppTests
//
//  The mascot menu-bar icon: full colour, picked by the button's appearance, a pressed
//  variant while the menu is open, a template fallback and an accessibility label.
//  Everything runs on a plain NSButton: no status item is created under tests.
//  The asset files themselves (app icon sizes, no Pock names) are checked by
//  scripts/tests/gates.sh, because app tests never read repo files.
//

import XCTest
@testable import TouchbarCustomizations

final class IconTests: XCTestCase {

	private static let colourNames: [NSImage.Name] = [
		.menuBarIconDark, .menuBarIconLight, .menuBarIconDarkPressed, .menuBarIconLightPressed
	]

	private func button(_ appearance: NSAppearance.Name) -> NSButton {
		let button = NSButton(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
		button.appearance = NSAppearance(named: appearance)
		return button
	}

	// MARK: assets

	func testColourMenuBarIconsExist() throws {
		XCTAssertEqual(Self.colourNames, [
			"menubar-icon-dark", "menubar-icon-light", "menubar-icon-dark-pressed", "menubar-icon-light-pressed"
		])
		for name in Self.colourNames {
			let image = try XCTUnwrap(NSImage(named: name), "\(name) is missing")
			XCTAssertFalse(image.isTemplate, "\(name) must be full colour")
			XCTAssertEqual(image.size, NSSize(width: 18, height: 18), "\(name)")
		}
	}

	func testTemplateFallbackStillExists() throws {
		XCTAssertEqual(NSImage.Name.menuBarIcon, "menubar-icon")
		let image = try XCTUnwrap(NSImage(named: .menuBarIcon))
		XCTAssertTrue(image.isTemplate)
		XCTAssertEqual(image.size, NSSize(width: 18, height: 18))
	}

	// MARK: appearance and pressed state

	func testAppearancePicksDarkOrLightImage() {
		let dark = button(.darkAqua)
		let darkController = MenuBarIconController(button: dark)
		XCTAssertEqual(darkController.currentImageName, .menuBarIconDark)
		XCTAssertTrue(dark.image === NSImage(named: .menuBarIconDark))

		let light = button(.aqua)
		let lightController = MenuBarIconController(button: light)
		XCTAssertEqual(lightController.currentImageName, .menuBarIconLight)
		XCTAssertTrue(light.image === NSImage(named: .menuBarIconLight))

		/// Same controller, new appearance: the image follows.
		light.appearance = NSAppearance(named: .darkAqua)
		XCTAssertEqual(lightController.currentImageName, .menuBarIconDark)
		XCTAssertTrue(light.image === NSImage(named: .menuBarIconDark))
		dark.appearance = NSAppearance(named: .aqua)
		XCTAssertEqual(darkController.currentImageName, .menuBarIconLight)
		XCTAssertTrue(dark.image === NSImage(named: .menuBarIconLight))
	}

	func testPressedImageWhileMenuIsOpen() {
		let dark = button(.darkAqua)
		let darkController = MenuBarIconController(button: dark)
		darkController.menuWillOpen()
		XCTAssertTrue(darkController.isMenuOpen)
		XCTAssertTrue(dark.image === NSImage(named: .menuBarIconDarkPressed))
		darkController.menuDidClose()
		XCTAssertFalse(darkController.isMenuOpen)
		XCTAssertTrue(dark.image === NSImage(named: .menuBarIconDark))

		let light = button(.aqua)
		let lightController = MenuBarIconController(button: light)
		lightController.menuWillOpen()
		XCTAssertTrue(light.image === NSImage(named: .menuBarIconLightPressed))
		/// Appearance changes while the menu is open: pressed image of the new appearance.
		light.appearance = NSAppearance(named: .darkAqua)
		XCTAssertTrue(light.image === NSImage(named: .menuBarIconDarkPressed))
		lightController.menuDidClose()
		XCTAssertTrue(light.image === NSImage(named: .menuBarIconDark))
	}

	func testMenuBarImageIsNeverTemplate() {
		for appearance in [NSAppearance.Name.darkAqua, .aqua] {
			let button = button(appearance)
			let controller = MenuBarIconController(button: button)
			XCTAssertEqual(button.image?.isTemplate, false)
			controller.menuWillOpen()
			XCTAssertEqual(button.image?.isTemplate, false)
			button.appearance = NSAppearance(named: appearance == .aqua ? .darkAqua : .aqua)
			XCTAssertEqual(button.image?.isTemplate, false)
			controller.menuDidClose()
			XCTAssertEqual(button.image?.isTemplate, false)
		}
	}

	/// Even if a colour image were marked as a template, the controller shows it in colour.
	func testColourImageIsForcedOutOfTemplate() {
		let tinted = NSImage(size: NSSize(width: 18, height: 18))
		tinted.isTemplate = true
		let button = button(.darkAqua)
		_ = MenuBarIconController(button: button, imageProvider: { $0 == .menuBarIconDark ? tinted : nil })
		XCTAssertTrue(button.image === tinted)
		XCTAssertFalse(tinted.isTemplate)
	}

	func testStatusItemHasAccessibilityLabel() {
		let button = button(.aqua)
		let controller = MenuBarIconController(button: button)
		XCTAssertEqual(button.accessibilityLabel(), "Touchbar Customizations")
		XCTAssertEqual(button.image?.accessibilityDescription, "Touchbar Customizations")
		controller.menuWillOpen()
		XCTAssertEqual(button.accessibilityLabel(), "Touchbar Customizations")
		XCTAssertEqual(button.image?.accessibilityDescription, "Touchbar Customizations")
	}

	func testFallsBackToTemplateWhenColourImageMissing() throws {
		let template = NSImage(size: NSSize(width: 18, height: 18))
		template.isTemplate = true
		let provider: (NSImage.Name) -> NSImage? = { $0 == .menuBarIcon ? template : nil }
		let button = button(.darkAqua)
		let controller = MenuBarIconController(button: button, imageProvider: provider)
		XCTAssertTrue(button.image === template)
		XCTAssertEqual(controller.currentImageName, .menuBarIcon)
		XCTAssertTrue(template.isTemplate, "the fallback stays a template so the system tints it")
		XCTAssertEqual(button.accessibilityLabel(), "Touchbar Customizations")
		controller.menuWillOpen()
		XCTAssertTrue(button.image === template)
		controller.menuDidClose()
		XCTAssertTrue(button.image === template)
	}

	/// No image at all: no trap, the button shows a short title instead.
	func testFallsBackToTitleWhenNoImageLoads() {
		let button = button(.aqua)
		let controller = MenuBarIconController(button: button, imageProvider: { _ in nil })
		XCTAssertNil(button.image)
		XCTAssertNil(controller.currentImageName)
		XCTAssertFalse(button.title.isEmpty)
		XCTAssertEqual(button.accessibilityLabel(), "Touchbar Customizations")
		controller.menuWillOpen()
		controller.menuDidClose()
		XCTAssertNil(button.image)
	}

	// MARK: AppDelegate wiring (no status item is created)

	func testAppDelegateForwardsMenuOpenAndClose() {
		let delegate = AppDelegate()
		let button = button(.aqua)
		delegate.menuBarIconController = MenuBarIconController(button: button)
		delegate.menuWillOpen(NSMenu())
		XCTAssertTrue(button.image === NSImage(named: .menuBarIconLightPressed))
		delegate.menuDidClose(NSMenu())
		XCTAssertTrue(button.image === NSImage(named: .menuBarIconLight))
	}

	// MARK: widget snapshot

	func testDefaultSnapshotWithoutIconDoesNotTrap() {
		let view = PKWidgetTouchBarItem.defaultSnapshotView(title: "Clock", icon: nil)
		XCTAssertTrue(([view] + view.recursiveSubviews).compactMap { $0 as? NSImageView }.isEmpty)
		let withIcon = PKWidgetTouchBarItem.defaultSnapshotView(title: "Clock", icon: NSImage(named: .menuBarIcon))
		XCTAssertEqual(([withIcon] + withIcon.recursiveSubviews).compactMap { $0 as? NSImageView }.count, 1)
	}

	/// The Customize palette shows Esc as on the row: its pixel caps, with no grey box.
	func testEscPaletteSnapshotHasNoBox() throws {
		_ = makeIsolatedDefaults(for: self)
		let info = try XCTUnwrap(BuiltInWidgets.all.first { $0.bundleIdentifier == BuiltInWidgets.escIdentifier })
		let item = try XCTUnwrap(PKWidgetTouchBarItem(widget: info))
		let snapshot = item.snapshotView
		for view in [snapshot] + snapshot.recursiveSubviews {
			XCTAssertNil(view.layer?.backgroundColor, "\(view) is filled")
			XCTAssertEqual(view.layer?.cornerRadius ?? 0, 0, "\(view) is rounded")
			XCTAssertFalse(view is NSBox)
		}
		let image = try XCTUnwrap(([snapshot] + snapshot.recursiveSubviews).compactMap { ($0 as? NSImageView)?.image }.first)
		XCTAssertEqual(image.size, EscButton.size)
		let button = try XCTUnwrap(item.view as? NSButton)
		XCTAssertFalse(button.isBordered, "the button is left as it was")
		XCTAssertEqual(button.bezelStyle, .regularSquare)
	}
}
