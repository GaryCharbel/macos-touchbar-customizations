//
//  PreferencesLookTests.swift
//  AppTests
//
//  Preferences and the Widgets manager in the pixel look. The windows are built, never
//  shown; defaults are in memory and the presenter records, so nothing reaches the real
//  Touch Bar or Gary's settings.
//

import XCTest
import CoreText
import PockKit
@testable import TouchbarCustomizations

/// A login item that is never registered.
private final class StillLoginItem: LoginItem {
	var status: LoginItemStatus = .disabled
	func setEnabled(_ on: Bool) throws {}
	func openSettings() {}
}

final class PreferencesLookTests: XCTestCase {

	override func setUp() {
		super.setUp()
		installRecordingPresenter()
		Preferences.loginItem = StillLoginItem()
	}

	override func tearDown() {
		Preferences.loginItem = MainAppLoginItem()
		super.tearDown()
	}

	// MARK: Helpers

	private func descendants(of view: NSView) -> [NSView] {
		view.subviews.flatMap { [$0] + descendants(of: $0) }
	}

	private func makePreferences() -> PreferencesViewController {
		let controller = PreferencesViewController()
		_ = controller.view
		return controller
	}

	private func makeManager(selecting identifier: String? = nil) -> WidgetsManagerViewController {
		let controller = WidgetsManagerViewController()
		controller.initialSelection = identifier
		_ = controller.view
		return controller
	}

	private func hasGlyphs(_ text: String, font: NSFont) -> Bool {
		var chars = Array(text.utf16)
		var glyphs = [CGGlyph](repeating: 0, count: chars.count)
		return CTFontGetGlyphsForCharacters(font as CTFont, &chars, &glyphs, chars.count)
	}

	private func isVisible(_ view: NSView, in root: NSView) -> Bool {
		view.isDescendant(of: root) && !view.isHiddenOrHasHiddenAncestor
	}

	// MARK: Windows

	func testNoBoxes() {
		for root in [makePreferences().view, makeManager().view] {
			let all = descendants(of: root)
			XCTAssertFalse(all.contains { $0 is NSBox }, "an NSBox is in \(type(of: root))")
			for button in all.compactMap({ $0 as? NSButton }) {
				// Checkboxes are controls the look allows; everything else draws no border.
				// A stock NSButton's role comes from its cell.
				if button.cell?.accessibilityRole() == .checkBox, !(button is NSPopUpButton) { continue }
				XCTAssertFalse(button.isBordered, "bordered button \(button.title)")
			}
			for popUp in all.compactMap({ $0 as? NSPopUpButton }) {
				XCTAssertFalse(popUp.isBordered)
			}
			if all.contains(where: { $0 is PixelTabButton }) {
				// Preferences: the four option checkboxes are pixel checkboxes, no system ones.
				XCTAssertEqual(all.filter { $0 is PixelCheckbox }.count, 4)
				XCTAssertEqual(all.filter { ($0 as? NSButton)?.cell?.accessibilityRole() == .checkBox }.count, 0)
			}
			// The pixel switch is a control of its own, not an NSButton.
			XCTAssertFalse(all.contains { $0 is PixelSwitch && $0 is NSButton })
		}
	}

	/// DEFAULT TOUCH BAR SHOWS: fits the 600 pt window, inside its margin, in every mode.
	func testDefaultModeRowFitsInEveryMode() {
		let controller = PreferencesViewController()
		let window = AppController.shared.makeWindow(for: controller)
		controller.selectTab(0)
		let popUp = controller.defaultTouchBarPresentationModePopUp
		XCTAssertGreaterThan(popUp.numberOfItems, 1)
		for index in 0..<popUp.numberOfItems {
			popUp.selectItem(at: index)
			popUp.invalidateIntrinsicContentSize()
			window.layoutIfNeeded()
			XCTAssertEqual(window.frame.width, 600, popUp.titleOfSelectedItem ?? "")
			let frame = popUp.convert(popUp.bounds, to: nil)
			XCTAssertLessThanOrEqual(frame.maxX, 600 - PreferencesViewController.Layout.margin, popUp.titleOfSelectedItem ?? "")
			let desc = controller.defaultTouchBarPresentationModeDesc
			XCTAssertGreaterThanOrEqual(desc.convert(desc.bounds, to: nil).minY, 0, "the pane still fits the window's height")
		}
		window.contentViewController = nil
	}

	/// Copy shows no Markdown and spells -ize throughout, as the app's name does.
	func testCopyHasNoBackticksAndOneSpelling() throws {
		let url = try XCTUnwrap(Bundle(for: AppDelegate.self).url(forResource: "Localisations", withExtension: "strings"))
		let strings = try XCTUnwrap(NSDictionary(contentsOfFile: url.path) as? [String: String])
		for (key, value) in strings {
			XCTAssertFalse(value.contains("`"), key)
			XCTAssertFalse(value.lowercased().contains("customis"), key)
		}
		XCTAssertEqual("menu.customization".localized.uppercased(), "CUSTOMIZATION")
		XCTAssertEqual("preferences.double-control.desc".localized,
					   "Double press the ^Control key to switch between Touchbar Customizations and the system Touch Bar.")
	}

	func testBothWindowsUseTheLook() {
		for controller in [PreferencesViewController(), WidgetsManagerViewController()] as [NSViewController] {
			let window = AppController.shared.makeWindow(for: controller)
			XCTAssertEqual(window.backgroundColor, Palette.outline.nsColor)
			XCTAssertEqual(window.appearance?.name, .darkAqua)
			XCTAssertFalse(window.isVisible)
			// Nothing in any tab pushes the window wider than its design size.
			if let preferences = controller as? PreferencesViewController {
				for tab in 0..<3 {
					preferences.selectTab(tab)
					window.layoutIfNeeded()
					XCTAssertEqual(window.frame.size, NSSize(width: 600, height: 470), "tab \(tab)")
				}
			} else {
				window.layoutIfNeeded()
				XCTAssertEqual(window.frame.size, NSSize(width: 840, height: 500))
			}
			window.contentViewController = nil
		}
	}

	// MARK: Preferences

	func testPreferencesHasThreeTabs() {
		let controller = makePreferences()
		XCTAssertEqual(controller.tabButtons.map(\.title), ["GENERAL", "WIDGETS", "CURSOR"])
		let general: [NSView] = [
			controller.allowBlankTouchBarCheckbox, controller.allowBlankTouchBarDescriptionLabel,
			controller.launchAtLoginCheckbox,
			controller.layoutStyleWithControlStripButton, controller.layoutStyleFullWidthButton,
			controller.doubleControlTitleLabel, controller.doubleControlDescriptionLabel,
			controller.defaultTouchBarPresentationModePopUp, controller.defaultTouchBarPresentationModeDesc,
		]
		let widgets: [NSView] = controller.widgetRows.map(\.toggle) + [controller.customizeRowButton]
		let cursor: [NSView] = [controller.enableMouseSupportCheckbox, controller.showTrackingAreaCheckbox]
		XCTAssertEqual(controller.widgetRows.count, BuiltInWidgets.all.count)
		for (index, views) in [general, widgets, cursor].enumerated() {
			controller.selectTab(index)
			for view in views {
				XCTAssertTrue(isVisible(view, in: controller.view), "tab \(index): \(view) not reachable")
			}
			let others = [general, widgets, cursor].enumerated().filter { $0.offset != index }.flatMap(\.element)
			for view in others {
				XCTAssertFalse(isVisible(view, in: controller.view), "tab \(index) also shows \(view)")
			}
		}
		XCTAssertEqual(controller.customizeRowButton.title, "CUSTOMIZE ROW…")
	}

	func testActiveTabHighlight() {
		let controller = makePreferences()
		for active in 0..<3 {
			controller.selectTab(active)
			for (index, tab) in controller.tabButtons.enumerated() {
				let isActive = index == active
				XCTAssertEqual(tab.isActive, isActive)
				XCTAssertEqual(tab.labelFont, isActive ? .bold : .regular)
				XCTAssertEqual(tab.labelColor, isActive ? Palette.nearWhite : Palette.faceShade)
				XCTAssertFalse(tab.isBordered)
				XCTAssertEqual(tab.isAccessibilitySelected(), isActive)
				XCTAssertEqual(tab.accessibilityValue() as? NSNumber, isActive ? 1 : 0)
				XCTAssertEqual(tab.accessibilityRole(), .radioButton)
			}
			let tab = controller.tabButtons[active]
			let line = controller.tabUnderline
			XCTAssertEqual(line.fillColor, Palette.lavender)
			XCTAssertEqual(line.frame.height, 2)
			XCTAssertEqual(line.frame.minX, tab.frame.minX)
			XCTAssertEqual(line.frame.width, CGFloat(PixelText.width(tab.title, font: .bold, pointsPerPixel: 2)))
			// Top of the line 16 pt below the cap top: 6 pt under the baseline.
			XCTAssertEqual(line.frame.maxY, tab.frame.maxY - 16)
			XCTAssertEqual(descendants(of: controller.view).filter { $0 is PixelFillView }.count, 1, "one underline only")
		}
	}

	func testNoPockTextInPreferences() {
		// The credit line lives only in About; Preferences shows no "Pock" anywhere.
		let controller = makePreferences()
		for view in descendants(of: controller.view) {
			let texts: [String] = [
				(view as? NSTextField)?.stringValue, (view as? NSButton)?.title,
				view.accessibilityLabel(),
			].compactMap { $0 } + ((view as? NSPopUpButton)?.itemTitles ?? [])
			for text in texts {
				XCTAssertFalse(text.lowercased().contains("pock"), "Preferences shows \"\(text)\"")
			}
		}
	}

	func testNoPockAppIconImage() {
		let controller = makePreferences()
		for view in descendants(of: controller.view) {
			if let imageView = view as? NSImageView {
				XCTAssertNotEqual(imageView.image?.name(), "pock-app-icon")
			}
			if let button = view as? NSButton {
				XCTAssertNotEqual(button.image?.name(), "pock-app-icon")
			}
		}
	}

	func testLabelsUseSilkscreen() {
		for root in [makePreferences().view, makeManager(selecting: BuiltInWidgets.escIdentifier).view] {
			for field in descendants(of: root).compactMap({ $0 as? NSTextField }) {
				let font = field.font
				XCTAssertEqual(font?.familyName, "Silkscreen", "\(field.stringValue)")
				XCTAssertTrue(PixelFont.isOnGrid(font?.pointSize ?? 0), "\(field.stringValue) at \(font?.pointSize ?? 0) pt")
				if let font {
					XCTAssertTrue(hasGlyphs(field.stringValue, font: font), "Silkscreen lacks a glyph in \(field.stringValue)")
				}
			}
			for checkbox in descendants(of: root).compactMap({ $0 as? PixelCheckbox }) {
				XCTAssertEqual(checkbox.titleFont.familyName, "Silkscreen", checkbox.title)
				XCTAssertTrue(hasGlyphs(checkbox.title, font: checkbox.titleFont), checkbox.title)
			}
			for button in descendants(of: root).compactMap({ $0 as? NSButton }) where !button.title.isEmpty {
				let font = button.attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
				XCTAssertEqual(font?.familyName, "Silkscreen", button.title)
			}
		}
	}

	func testLayoutThumbnailsAreNotPockArt() throws {
		// Pock's pictures were 1063 x 119 pt; the generated ones are 160 x 22 pt with 1x and 2x reps.
		for name in ["layout-style-control-strip", "layout-style-full-width"] {
			let image = try XCTUnwrap(NSImage(named: name), name)
			XCTAssertEqual(image.size, NSSize(width: 160, height: 22), name)
			let widths = Set(image.representations.map(\.pixelsWide))
			XCTAssertEqual(widths, [160, 320], name)
		}
	}

	func testLayoutThumbnailsShowAtNativeSize() {
		let controller = makePreferences()
		controller.view.layoutSubtreeIfNeeded()
		for button in [controller.layoutStyleWithControlStripButton, controller.layoutStyleFullWidthButton] {
			XCTAssertEqual(button.frame.size, NSSize(width: 160, height: 22))
			XCTAssertEqual(button.imageScaling, .scaleNone)
		}
	}

	func testLayoutChoiceHasMarker() {
		Preferences[.layoutStyle] = LayoutStyle.fullWidth.rawValue
		let controller = makePreferences()
		XCTAssertTrue(controller.layoutStyleWithControlStripMarker.isHidden)
		XCTAssertFalse(controller.layoutStyleFullWidthMarker.isHidden)
		XCTAssertEqual(controller.layoutStyleFullWidthLabel.textColor, Palette.nearWhite.nsColor)
		XCTAssertEqual(controller.layoutStyleWithControlStripLabel.textColor, Palette.faceShade.nsColor)
	}

	func testDefaultTouchBarPopupWritesModeWhileRowHidden() throws {
		let presenter = installRecordingPresenter()
		Preferences.loginItem = StillLoginItem()
		Preferences[.userDefinedPresentationMode] = PresentationMode.app.rawValue
		let controller = makePreferences()
		let popUp = controller.defaultTouchBarPresentationModePopUp
		let target = try XCTUnwrap(PresentationMode.allCases.without(.undefined).firstIndex(of: .fullControlStrip))
		popUp.selectItem(at: target)
		XCTAssertNotNil(popUp.action)
		NSApp.sendAction(try XCTUnwrap(popUp.action), to: popUp.target, from: popUp)
		XCTAssertEqual(Preferences[.userDefinedPresentationMode] as PresentationMode, .fullControlStrip)
		XCTAssertEqual(presenter.presentationModeWrites, [.fullControlStrip])
	}

	func testLayoutChoicesReportSelection() {
		Preferences[.layoutStyle] = LayoutStyle.withControlStrip.rawValue
		let controller = makePreferences()
		let strip = controller.layoutStyleWithControlStripButton, full = controller.layoutStyleFullWidthButton
		XCTAssertEqual(strip.accessibilityRole(), .radioButton)
		XCTAssertEqual(full.accessibilityRole(), .radioButton)
		XCTAssertEqual(strip.accessibilityValue() as? NSNumber, 1)
		XCTAssertEqual(full.accessibilityValue() as? NSNumber, 0)
		XCTAssertTrue(strip.isAccessibilitySelected())
		XCTAssertFalse(full.isAccessibilitySelected())
		full.performClick(nil)
		XCTAssertEqual(strip.accessibilityValue() as? NSNumber, 0)
		XCTAssertEqual(full.accessibilityValue() as? NSNumber, 1)
		XCTAssertTrue(full.isAccessibilitySelected())
	}

	func testPopUpDrawsPixelArrow() {
		let controller = makePreferences()
		let popUp = controller.defaultTouchBarPresentationModePopUp
		XCTAssertTrue(popUp is PixelPopUpButton)
		XCTAssertEqual((popUp.cell as? NSPopUpButtonCell)?.arrowPosition, .noArrow)
		XCTAssertEqual(PixelPopUpButton.arrow, PixelMask(width: 5, height: 3, bits: [
			true, true, true, true, true,
			false, true, true, true, false,
			false, false, true, false, false,
		]))
	}

	func testDefaultTouchBarTextNamesSystemSettings() {
		let text = makePreferences().defaultTouchBarPresentationModeDesc.stringValue
		XCTAssertTrue(text.contains("SYSTEM SETTINGS > KEYBOARD"), text)
		XCTAssertFalse(text.contains("SYSTEM PREFERENCES"), text)
		XCTAssertFalse(text.contains("`"), text)
	}

	// MARK: Widgets manager

	/// A pane with nothing to reset shows no reset button; one with settings does.
	func testResetButtonOnlyForPanesWithSettings() {
		let discord = makeManager(selecting: BuiltInWidgets.discordIdentifier)
		XCTAssertTrue(discord.children.contains { $0 is DiscordPreferencesViewController })
		XCTAssertTrue(discord.widgetPreferencesResetButton.isHidden)

		let nowPlaying = makeManager(selecting: BuiltInWidgets.nowPlayingIdentifier)
		XCTAssertTrue(nowPlaying.children.contains { $0 is NowPlayingPreferencesViewController })
		XCTAssertFalse(nowPlaying.widgetPreferencesResetButton.isHidden)
	}

	/// CUSTOMIZE ROW… and RESET PREFERENCES… sit on one baseline at the bottom.
	func testBottomButtonsShareABaseline() {
		let controller = makeManager(selecting: BuiltInWidgets.nowPlayingIdentifier)
		let window = AppController.shared.makeWindow(for: controller)
		window.layoutIfNeeded()
		XCTAssertEqual(controller.customizeRowButton.frame.minY, controller.widgetPreferencesResetButton.frame.minY)
		XCTAssertEqual(controller.customizeRowButton.lastBaselineOffsetFromBottom,
					   controller.widgetPreferencesResetButton.lastBaselineOffsetFromBottom)
		window.contentViewController = nil
	}

	/// The no-selection title fits beside the list without truncating.
	func testNoSelectionTitleFits() {
		let controller = makeManager()
		let window = AppController.shared.makeWindow(for: controller)
		window.layoutIfNeeded()
		let label = controller.widgetNameLabel
		label.stringValue = "widgets-manager.list.select-widget".localized.uppercased()
		let available = controller.view.bounds.width - WidgetsManagerViewController.Layout.detailX - 24
		XCTAssertLessThanOrEqual(label.intrinsicContentSize.width, available)
		window.contentViewController = nil
	}

	func testAuthorAndVersionStillShown() throws {
		let esc = try XCTUnwrap(BuiltInWidgets.all.first { $0.bundleIdentifier == BuiltInWidgets.escIdentifier })
		let controller = makeManager(selecting: esc.bundleIdentifier)
		XCTAssertEqual(controller.widgetNameLabel.stringValue, esc.name.uppercased())
		XCTAssertTrue(controller.widgetAuthorLabel.stringValue.contains(esc.author.uppercased()), controller.widgetAuthorLabel.stringValue)
		XCTAssertTrue(controller.widgetVersionLabel.stringValue.contains(esc.fullVersion), controller.widgetVersionLabel.stringValue)
		XCTAssertTrue(isVisible(controller.widgetAuthorLabel, in: controller.view))
		XCTAssertTrue(isVisible(controller.widgetVersionLabel, in: controller.view))
		XCTAssertEqual(controller.customizeRowButton.title, "CUSTOMIZE ROW…")
	}

	func testSelectedRowHasArrowMarker() throws {
		let controller = makeManager(selecting: BuiltInWidgets.launcherIdentifier)
		let table = controller.tableView!
		XCTAssertEqual(table.selectedRow, 1)
		for row in 0..<table.numberOfRows {
			let cell = try XCTUnwrap(controller.tableView(table, viewFor: nil, row: row) as? PKWidgetCellView)
			let selected = row == 1
			XCTAssertEqual(cell.marker.isHidden, !selected, "row \(row)")
			XCTAssertEqual(cell.nameLabel.textColor == Palette.nearWhite.nsColor, selected, "row \(row)")
			XCTAssertEqual(cell.nameLabel.font?.fontName.contains("Bold") == true, selected, "row \(row)")
		}
	}

	func testLauncherPaneSelectedRowHasArrowMarker() throws {
		let locator = FakeAppLocator()
		locator.urls = [
			"com.example.a": URL(fileURLWithPath: "/Applications/Alpha.app"),
			"com.example.b": URL(fileURLWithPath: "/Applications/Beta.app"),
		]
		let store = LauncherStore(locator: locator, notificationCenter: NotificationCenter())
		store.add("com.example.a")
		store.add("com.example.b")
		let pane = LauncherPreferencesViewController()
		pane.store = store
		_ = pane.view
		let table = try XCTUnwrap(descendants(of: pane.view).compactMap { $0 as? NSTableView }.first)
		table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
		for row in 0..<2 {
			let cell = try XCTUnwrap(pane.tableView(table, viewFor: nil, row: row))
			let marker = try XCTUnwrap(descendants(of: cell).compactMap { $0 as? SelectionMarkerView }.first)
			let name = try XCTUnwrap(descendants(of: cell).compactMap { $0 as? NSTextField }.first { $0.stringValue == ["ALPHA", "BETA"][row] })
			XCTAssertEqual(marker.isHidden, row != 1, "row \(row)")
			XCTAssertEqual(name.textColor == Palette.nearWhite.nsColor, row == 1, "row \(row)")
			XCTAssertTrue(cell.isAccessibilityElement())
			XCTAssertEqual(cell.accessibilityRole(), .row)
		}
	}

	func testLauncherRemoveUsesHyphen() {
		let pane = LauncherPreferencesViewController()
		_ = pane.view
		let titles = descendants(of: pane.view).compactMap { ($0 as? NSButton)?.title }
		XCTAssertTrue(titles.contains("- REMOVE"), "\(titles)")
		XCTAssertFalse(titles.contains { $0.contains("\u{2212}") })
	}

	/// The switches reachable through the accessibility tree from `root`, as VoiceOver and
	/// System Events walk it, each with the roles of the elements above it.
	private func accessibleSwitches(from root: NSObject, above: [NSAccessibility.Role] = []) -> [(PixelSwitch, [NSAccessibility.Role])] {
		guard let children = (root as? NSView)?.accessibilityChildren() ?? (root as? NSAccessibilityElement)?.accessibilityChildren() else {
			return []
		}
		var found: [(PixelSwitch, [NSAccessibility.Role])] = []
		for case let child as NSObject in children {
			if let toggle = child as? PixelSwitch {
				found.append((toggle, above))
			}
			found += accessibleSwitches(from: child, above: above + [(child as? NSView)?.accessibilityRole() ?? (child as? NSAccessibilityElement)?.accessibilityRole() ?? .unknown])
		}
		return found
	}

	/// Each widget's switch, labelled with the widget's name, under no nested row.
	func testWidgetsTabSwitchesAreInTheAccessibilityTree() {
		_ = makeIsolatedDefaults(for: self)
		let controller = makePreferences()
		controller.selectTab(1)
		let switches = accessibleSwitches(from: controller.view)
		XCTAssertEqual(switches.map { $0.0.accessibilityLabel() }, BuiltInWidgets.all.map(\.name))
		for (toggle, above) in switches {
			XCTAssertFalse(above.contains(.row), "\(toggle.accessibilityLabel() ?? "?") sits in a row role")
			XCTAssertEqual(toggle.accessibilityRole(), .checkBox)
			XCTAssertEqual(toggle.accessibilitySubrole(), .switch)
		}
	}

	/// In the manager list the table's row view is the row; the cell inside it is not
	/// another one, and its switch carries the widget's name.
	func testWidgetCellExposesItsSwitch() throws {
		_ = makeIsolatedDefaults(for: self)
		let controller = makeManager()
		for (row, widget) in BuiltInWidgets.all.enumerated() {
			let cell = try XCTUnwrap(controller.tableView(controller.tableView, viewFor: nil, row: row) as? PKWidgetCellView)
			XCTAssertNotEqual(cell.accessibilityRole(), .row, widget.name)
			XCTAssertFalse(cell.isAccessibilityElement(), widget.name)
			let switches = accessibleSwitches(from: cell)
			XCTAssertEqual(switches.map { $0.0 }, [cell.toggle], widget.name)
			XCTAssertEqual(cell.toggle.accessibilityLabel(), widget.name)
			XCTAssertTrue(descendants(of: cell).filter { $0 is NSImageView }.isEmpty, "no status dot or badge")
		}
	}
}

// MARK: Pixel switch

final class PixelSwitchTests: XCTestCase {

	func testGridsFollowState() {
		let control = PixelSwitch()
		control.isOn = true
		XCTAssertEqual(control.currentGrid, PixelSwitch.Grids.on)
		control.isOn = false
		XCTAssertEqual(control.currentGrid, PixelSwitch.Grids.off)
		control.isEnabled = false
		XCTAssertEqual(control.currentGrid, PixelSwitch.Grids.offDisabled)
		control.isOn = true
		XCTAssertEqual(control.currentGrid, PixelSwitch.Grids.onDisabled)
		XCTAssertEqual(control.intrinsicContentSize, NSSize(width: 28, height: 12))
	}

	func testAccessibility() {
		let control = PixelSwitch()
		control.setAccessibilityLabel("Esc on")
		XCTAssertTrue(control.isAccessibilityElement())
		XCTAssertEqual(control.accessibilityRole(), .checkBox)
		XCTAssertEqual(control.accessibilitySubrole(), .switch)
		control.isOn = false
		XCTAssertEqual(control.accessibilityValue() as? NSNumber, 0)
		control.isEnabled = false
		XCTAssertFalse(control.accessibilityPerformPress())
		XCTAssertFalse(control.isOn)
	}
}

// MARK: Pixel checkbox

final class PixelCheckboxTests: XCTestCase {

	func testDrawsFromGridsAndReportsState() {
		let box = PixelCheckbox(title: "SHOW TRACKING AREA")
		XCTAssertEqual(box.state, .off)
		XCTAssertEqual(box.currentGrid, PixelCheckbox.Grids.off)
		box.state = .on
		XCTAssertEqual(box.currentGrid, PixelCheckbox.Grids.on)
		XCTAssertEqual(PixelCheckbox.Grids.on.count, 5)
		XCTAssertTrue(PixelCheckbox.Grids.on.allSatisfy { $0.count == 5 }, "10 x 10 pt on the 2 pt grid")
		XCTAssertEqual(box.titleFont.familyName, "Silkscreen")
		XCTAssertEqual(box.titleFont.pointSize, 16)
	}

	func testAccessibilityAndPress() {
		let box = PixelCheckbox(title: "ENABLE CURSOR SUPPORT")
		var actions = 0
		let target = ActionCounter { actions += 1 }
		box.target = target
		box.action = #selector(ActionCounter.fire)
		XCTAssertTrue(box.isAccessibilityElement())
		XCTAssertEqual(box.accessibilityRole(), .checkBox)
		XCTAssertEqual(box.accessibilityLabel(), "ENABLE CURSOR SUPPORT")
		XCTAssertEqual(box.accessibilityValue() as? NSNumber, 0)
		XCTAssertTrue(box.accessibilityPerformPress())
		XCTAssertEqual(box.state, .on)
		XCTAssertEqual(box.accessibilityValue() as? NSNumber, 1)
		box.performClick(nil)
		XCTAssertEqual(box.state, .off)
		XCTAssertEqual(actions, 2)
		box.isEnabled = false
		XCTAssertFalse(box.accessibilityPerformPress())
		box.performClick(nil)
		XCTAssertEqual(box.state, .off)
		XCTAssertEqual(actions, 2)
	}
}

private final class ActionCounter: NSObject {
	let body: () -> Void
	init(_ body: @escaping () -> Void) { self.body = body }
	@objc func fire() { body() }
}

// MARK: File-drag label

final class DraggingInfoLookTests: XCTestCase {

	func testDragLabelIsSilkscreenWithoutABox() throws {
		let view = RowTouchBarController.makeLookDraggingInfoView(filepath: URL(fileURLWithPath: "/tmp/Read Me.txt"))
		let label = try XCTUnwrap(view.subviews.flatMap { [$0] + $0.subviews }.compactMap { $0 as? PKScrollingLabel }.first)
		XCTAssertEqual(label.font.familyName, "Silkscreen")
		XCTAssertEqual(label.font.pointSize, 8)
		for sub in view.subviews {
			XCTAssertNil(sub.layer?.backgroundColor.flatMap { $0.alpha > 0 ? $0 : nil }, "a filled box behind the label")
		}
	}
}
