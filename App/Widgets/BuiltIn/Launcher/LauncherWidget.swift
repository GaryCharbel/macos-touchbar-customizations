//
//  LauncherWidget.swift
//  Touchbar Customizations
//
//  App shortcuts on the Touch Bar: one icon per app, a red dot under the ones
//  that are running, and "+ APPS" when the list is empty.
//

import AppKit
import PockKit

final class LauncherWidget: NSObject, PKWidget {

	static let identifier: String = BuiltInWidgets.launcherIdentifier
	static let spacing: CGFloat = 8

	var customizationLabel: String = "Launcher"
	var view: NSView!

	/// The app buttons, in list order (missing apps are skipped).
	private(set) var buttons: [LauncherButton] = []
	/// Shown instead of the buttons when there is nothing to launch.
	private(set) var addAppsButton: NSButton?

	private let store: LauncherStore
	private let notificationCenter: NotificationCenter
	private let workspaceCenter: NotificationCenter
	private let iconCache: LauncherIconCache
	private let openWidgetsManager: (String?) -> Void
	private var observers: [NSObjectProtocol] = []

	init(store: LauncherStore,
		 notificationCenter: NotificationCenter = .default,
		 workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
		 iconCache: LauncherIconCache = .shared,
		 openWidgetsManager: @escaping (String?) -> Void = { AppController.shared.openWidgetsManager(selecting: $0) }) {
		self.store = store
		self.notificationCenter = notificationCenter
		self.workspaceCenter = workspaceCenter
		self.iconCache = iconCache
		self.openWidgetsManager = openWidgetsManager
		super.init()
		buildView()
		observeRunningApps()
	}

	required convenience override init() {
		self.init(store: LauncherStore())
	}

	deinit {
		observers.forEach { workspaceCenter.removeObserver($0) }
	}

	// MARK: View

	private func buildView() {
		let locator = store.locator
		let iconCache = self.iconCache
		buttons = store.apps().compactMap { app in
			guard let url = app.url else {
				return nil
			}
			let icon = iconCache.icon(forPath: url.path, side: LauncherButton.iconSide) {
				locator.icon(forFile: url.path)
			}
			let button = LauncherButton(app: app, icon: icon)
			button.target = self
			button.action = #selector(tapApp(_:))
			return button
		}
		let views: [NSView]
		if buttons.isEmpty {
			let button = makeAddAppsButton()
			addAppsButton = button
			views = [button]
		} else {
			addAppsButton = nil
			views = buttons
		}
		let stack = NSStackView(views: views)
		stack.orientation = .horizontal
		stack.alignment = .centerY
		stack.spacing = LauncherWidget.spacing
		stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
		stack.detachesHiddenViews = false
		view = stack
		updateRunningDots()
	}

	private func makeAddAppsButton() -> NSButton {
		let image = PixelText.image("+ APPS", font: .regular, pointsPerPixel: 2, color: Palette.lavender)
		let button = NSButton(image: image, target: self, action: #selector(tapAddApps))
		button.isBordered = false
		button.bezelStyle = .regularSquare
		button.imagePosition = .imageOnly
		button.imageScaling = .scaleNone
		button.setButtonType(.momentaryChange)
		button.setAccessibilityLabel("Add apps")
		return button
	}

	// MARK: Running apps

	private func observeRunningApps() {
		let names = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
		observers = names.map { name in
			workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
				self?.updateRunningDots()
			}
		}
	}

	private func updateRunningDots() {
		for button in buttons {
			button.isRunning = store.locator.isRunning(bundleIdentifier: button.app.bundleIdentifier)
		}
	}

	// MARK: Actions

	@objc private func tapApp(_ sender: LauncherButton) {
		open(sender.app)
	}

	@objc private func tapAddApps() {
		openWidgetsManager(BuiltInWidgets.launcherIdentifier)
	}

	private func open(_ app: LauncherApp) {
		guard let url = app.url else {
			return
		}
		store.locator.openApplication(at: url)
		notificationCenter.post(name: .launcherDidOpenApp, object: app.bundleIdentifier)
	}

}

// MARK: Mouse support (as in Esc): a click opens the app under the cursor.

extension LauncherWidget: PKScreenEdgeMouseDelegate {

	private var clickableViews: [NSButton] {
		return buttons + (addAppsButton.map { [$0] } ?? [])
	}

	private func button(at location: NSPoint, in view: NSView) -> NSButton? {
		return clickableViews.first { $0.convert($0.bounds, to: view).contains(location) }
	}

	private func highlight(at location: NSPoint, in view: NSView) {
		let hovered = button(at: location, in: view)
		clickableViews.forEach { $0.isHighlighted = ($0 === hovered) }
	}

	func screenEdgeController(_ controller: PKScreenEdgeController, mouseEnteredAtLocation location: NSPoint, in view: NSView) {
		highlight(at: location, in: view)
	}

	func screenEdgeController(_ controller: PKScreenEdgeController, mouseMovedAtLocation location: NSPoint, in view: NSView) {
		highlight(at: location, in: view)
	}

	func screenEdgeController(_ controller: PKScreenEdgeController, mouseClickAtLocation location: NSPoint, in view: NSView) {
		highlight(at: location, in: view)
		guard let hit = button(at: location, in: view) else {
			return
		}
		if let launcherButton = hit as? LauncherButton {
			open(launcherButton.app)
		} else {
			tapAddApps()
		}
	}

	func screenEdgeController(_ controller: PKScreenEdgeController, mouseExitedAtLocation location: NSPoint, in view: NSView) {
		clickableViews.forEach { $0.isHighlighted = false }
	}

}
