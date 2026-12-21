//
//  AppDelegate.swift
//  Pock
//
//  Created by Pierluigi Galdi on 09/03/21.
//

import Cocoa

@main
class AppDelegate: NSObject, NSApplicationDelegate {

	/// MenuBar item and menu. The status item is created only by `addMainBarItem()`,
	/// which never runs under XCTest.
	private lazy var mainBarItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
	internal let mainBarMenu = NSMenu(title: "Touchbar Customizations")
	/// Picks the colour buddy head for the status item (appearance, menu open or closed).
	internal var menuBarIconController: MenuBarIconController?
	
	private var preferencesMenuItem: NSMenuBadgeItem!
	private var manageWidgetsMenuItem: NSMenuBadgeItem!

	/// `kill` (SIGTERM), SIGINT and SIGHUP quit normally, so the Touch Bar mode is restored (#15).
	private var terminationSignalHandler: TerminationSignalHandler?

	/// `true` when the app is the host of an XCTest run (no Touch Bar, no menu bar item)
	static var isRunningTests: Bool {
		return ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
	}

	func applicationDidFinishLaunching(_ aNotification: Notification) {
		/// Under tests present nothing: CI machines have no Touch Bar
		guard AppDelegate.isRunningTests == false else {
			return
		}
		/// Set Roger allowed log levels
		#if DEBUG
        Roger.allowedLevels = [.error, .debug, .info]
		#else
		Roger.allowedLevels = []
		#endif
		
		terminationSignalHandler = TerminationSignalHandler(signals: [SIGTERM, SIGINT, SIGHUP]) {
			NSApp.terminate(nil)
		}

		/// Add main bar menu item
		addMainBarItem()

		/// A row an earlier build saved empty gets the defaults, once (#14)
		SavedRowMigration.run(in: Preferences.store)

		/// Load installed widgets and prepare touch bar
		AppController.shared.reloadWidgets {
			AppController.shared.prepareTouchBarAtLaunch()
		}

		/// Deactivate Pock
		NSApp.deactivate()

	}
	
	func applicationWillTerminate(_ notification: Notification) {
		guard AppDelegate.isRunningTests == false else {
			return
		}
		/// Tear down Pock to be sure to reset user defined Touch Bar settings.
		AppController.shared.tearDownTouchBar()
	}

	// MARK: Setup main bar menu items
	private func addMainBarItem() {
		if let button = mainBarItem.button {
			menuBarIconController = MenuBarIconController(button: button)
			/// Create menu
			setupMainBarMenuItems()
			mainBarMenu.delegate = self
			mainBarItem.menu = mainBarMenu
		}
	}
	
	// MARK: Row menu
	private lazy var advancedMenuItem: NSMenuItem = {
		let menu = NSMenu(title: "menu.advanced".localized.uppercased())
		// Always dark, as the main menu, so the material matches the dark item fill.
		menu.appearance = NSAppearance(named: .darkAqua)
		menu.addItem(NSMenuHeader.new(title: "general.action.reload".localized))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.reload_app".localized,
			target: self,
			selector: #selector(selectAdvancedSectionItem(_:)),
			keyEquivalent: "r"
		))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.relaunch_app".localized,
			target: self,
			selector: #selector(selectAdvancedSectionItem(_:)),
			keyEquivalent: "R",
			isAlternate: true
		))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.reload_touchbar".localized,
			target: self,
			selector: #selector(selectAdvancedSectionItem(_:)),
			keyEquivalent: "s"
		))
		menu.addItem(NSMenuItemCustomView.new(
			title: "menu.advanced.relaunch_touchbar".localized,
			target: self,
			selector: #selector(selectAdvancedSectionItem(_:)),
			keyEquivalent: "S",
			isAlternate: true
		))
        menu.addItem(NSMenuItemCustomView.new(
            title: "menu.advanced.show_debug_console".localized,
            target: self,
            selector: #selector(selectAdvancedSectionItem(_:)),
            keyEquivalent: "d"
        ))
		let menuItem = NSMenuItem(title: "menu.advanced".localized.uppercased(), action: nil, keyEquivalent: "")
		menuItem.submenu = menu
		menuItem.view = NSMenuItemCustomView(item: menuItem)
		return menuItem
	}()
	
	// MARK: Main bar menu items
	// swiftlint:disable function_body_length
	internal func setupMainBarMenuItems() {
		// Always dark, so the menu's own material matches the dark item fill in light mode
		// too and no lighter rim reads as a border.
		mainBarMenu.appearance = NSAppearance(named: .darkAqua)
		// MARK: About Pock
		mainBarMenu.addItem(NSMenuHeader.new(title: "menu.general".localized))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.about".localized,
			target: self,
			selector: #selector(openAboutPanel),
			keyEquivalent: nil
		))
		
		// MARK: Preferences
		preferencesMenuItem = NSMenuBadgeItemView.item(
			title: "menu.preferences".localized,
			target: self,
			selector: #selector(openPreferences),
			keyEquivalent: ","
		)
		mainBarMenu.addItem(preferencesMenuItem)
		
		// MARK: Widgets
		mainBarMenu.addItem(NSMenuHeader.new(title: "menu.widgets".localized))
		manageWidgetsMenuItem = NSMenuBadgeItemView.item(
			title: "menu.widgets.manage-widgets".localized,
			target: self,
			selector: #selector(openWidgetsManager),
			keyEquivalent: "m"
		)
		mainBarMenu.addItem(manageWidgetsMenuItem)
		
		// MARK: Customize Touch Bar
		mainBarMenu.addItem(NSMenuHeader.new(title: "menu.customization".localized))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.customization.touch-bar".localized,
			target: self,
			selector: #selector(openCustomizationPalette),
			keyEquivalent: "p"
		))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.customization.control-strip".localized,
			target: self,
			selector: #selector(openCustomizationPalette),
			keyEquivalent: "c"
		))
		
		// MARK: Row (the submenu item is its own title; no header of the same name above it)
		mainBarMenu.addItem(advancedMenuItem)
		// Holding ⌥ swaps the Row item (the item directly above) for the debug console.
		let debugConsoleItem = NSMenuItemCustomView.new(
			title: "menu.debug-console".localized,
			target: self,
			selector: #selector(showDebugConsole),
			keyEquivalent: nil,
			isAlternate: true
		)
		debugConsoleItem.keyEquivalentModifierMask = .option
		mainBarMenu.addItem(debugConsoleItem)
		
		// MARK: Quit Pock
		mainBarMenu.addItem(NSMenuHeader.new(title: "menu.goodbye".localized))
		mainBarMenu.addItem(NSMenuItemCustomView.new(
			title: "menu.quit".localized,
			target: NSApp,
			selector: #selector(NSApp.terminate(_:)),
			keyEquivalent: "q"
		))
		
		// MARK: Set indentation level for advanced menu
		if #available(macOS 11, *) {
			return
		}
	}
	// swiftlint:enable function_body_length
	
	// MARK: Open about panel
	@objc func openAboutPanel() {
		AboutWindowController.shared.present()
	}
	
	// MARK: Open preferences
	@objc private func openPreferences() {
		AppController.shared.openController(PreferencesViewController())
	}
	
	// MARK: Open widgets manager
	@objc private func openWidgetsManager() {
		AppController.shared.openController(WidgetsManagerViewController())
	}
	
	// MARK: Open customization menu
	@objc private func openCustomizationPalette(_ sender: NSMenuItem) {
		switch sender.keyEquivalent {
		case "p":
			AppController.shared.openRowCustomizationPalette()
		case "c":
			AppController.shared.openControlStripCustomizationPalette()
		default:
			return
		}
	}
	
	// MARK: Select advanced section item
	@objc private func selectAdvancedSectionItem(_ sender: NSMenuItem) {
        switch sender.keyEquivalent {
        case "r":
            AppController.shared.reload(shouldReloadWidgets: true)
        case "R":
            AppController.shared.relaunch()
        case "s":
            TouchBarHelper.reloadTouchBarAgent()
        case "S":
            TouchBarHelper.reloadTouchBarServer { _ in
                NSApp.activate(ignoringOtherApps: true)
            }
        case "d":
            AppController.shared.showDebugConsole()
        default:
            return
        }
	}
	
    // MARK: Show debug console
    @objc private func showDebugConsole() {
        AppController.shared.showDebugConsole()
    }

}

// MARK: Menu open and close (pressed menu-bar icon)
extension AppDelegate: NSMenuDelegate {

	func menuWillOpen(_ menu: NSMenu) {
		menuBarIconController?.menuWillOpen()
	}

	func menuDidClose(_ menu: NSMenu) {
		menuBarIconController?.menuDidClose()
	}
}
