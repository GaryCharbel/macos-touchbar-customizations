//
//  AppController.swift
//  Pock
//
//  Created by Pierluigi Galdi on 10/03/21.
//

import Foundation
import Combine
import Magnet
import PockKit

internal struct MessageAction {
	internal enum Key: String {
		case none = "", esc = "\u{1b}", enter = "\r"
	}
	typealias MessageActionHandler = () -> Void
	let title: String
	let key: Key
	let action: MessageActionHandler?
	internal init(title: String, key: Key = .none, action: MessageActionHandler? = nil) {
		self.title = title
		self.key = key
		self.action = action
	}
}

// swiftlint:disable file_length
internal class AppController: NSResponder {
	
	/// Singleton
	static let shared = AppController()

	/// Double `ctrl` hotkey
	private(set) var doubleCtrlHotKey: HotKey?
	
	/// Current window controller
	private var windowController: NSWindowController?
    
    /// Debug console controller
    private var debugConsoleController: NSWindowController?

	/// Private initialiser
	private override init() {
		super.init()
		// Under XCTest nothing touches the system: no hot key, no presentation-mode write,
		// no swizzles, no screen lock listeners (and no real defaults are read).
		if !AppDelegate.isRunningTests {
			if Preferences[.showDebugConsoleOnLaunch] {
				showDebugConsole()
			}
			// Records the user's mode; a mode left by a killed run is not taken for it (#15).
			_ = PresentationModeRecovery.resolveAtLaunch(currentMode: TouchBarHelper.currentPresentationMode)
			TouchBarHelper.swizzleFunctions()
			registerDoubleControlHotKey()
			startListeningForScreenLockNotifications()
			startListeningForSleepNotifications()
		}
		registerForInternalNotifications()
	}
	
	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}
	
	/// Core
	private(set) var navigationController: PKTouchBarNavigationController!
	private(set) var rowController: RowTouchBarController?

	internal var isVisible: Bool {
		return rowController?.isVisible ?? false
	}

	/// The bar is up: the row is on screen, or a controller pushed over it (the lyrics view) is.
	/// A push marks the row itself not visible, so `rowController?.isVisible` alone reads "down".
	internal var isBarUp: Bool {
		guard let row = rowController else {
			return false
		}
		if row.isVisible {
			return true
		}
		guard let top = navigationController?.visibleController, top !== row else {
			return false
		}
		return top.isVisible
	}
    
    internal private(set) var isLocked: Bool = false
    
    /// Screen lock subscriptions (only these; the count below relies on it)
    private var screenLockSubscriptions = Set<AnyCancellable>()
    /// Number of active screen lock subscriptions (zero under tests).
    internal var screenLockObserverCount: Int { screenLockSubscriptions.count }
    private func startListeningForScreenLockNotifications() {
        let notificationCenter = DistributedNotificationCenter.default()
        // listen for `screen is locked`
        notificationCenter.publisher(for: .init("com.apple.screenIsLocked")).sink { [weak self] _ in
            self?.screenDidLock()
        }.store(in: &screenLockSubscriptions)
        // listen for `screen is unlocked`
        notificationCenter.publisher(for: .init("com.apple.screenIsUnlocked")).sink { [weak self] _ in
            self?.screenDidUnlock()
        }.store(in: &screenLockSubscriptions)
    }
	
	/// Marks the Touch Bar dimmed or not (App/Private); the dim swizzle tears the row down.
	/// Inert under XCTest, like `PrivateAPI.presenter`; tests replace it.
	internal var markTouchBarDimmed: (Bool) -> Void = AppDelegate.isRunningTests ? { _ in } : { TouchBarHelper.markTouchBarAsDimmed($0) }

	/// DFRFoundation's status word (App/Private). `nil` under XCTest, so no test depends on the
	/// real bar being dimmed; tests replace it with a stub.
	internal var dfrStatus: () -> UInt32? = AppDelegate.isRunningTests ? { nil } : { PrivateAPI.touchBarStatus }

	/// Lock: the row comes down (through the dim swizzle) and stays down until unlock.
	internal func screenDidLock() {
		Roger.debug("Screen is locked. Tearing down RowTouchBarController...")
		isLocked = true
		refreshRowActivity()
		markTouchBarDimmed(true)
	}

	/// Unlock: bring the row back unless it is already up, the user hid it, or the bar is still dimmed.
	internal func screenDidUnlock() {
		isLocked = false
		refreshRowActivity()
		if isBarUp {
			Roger.debug("Screen is unlocked. RowTouchBarController is already visible...")
		} else if !canPresentRow {
			// Still idle-dimmed: presenting now shows the row without the Control Strip (#15).
			// The undim swizzle calls `touchBarDidWake()` when the bar is available.
			Roger.debug("Screen is unlocked. Touch Bar is dimmed; waiting for it to wake...")
		} else {
			Roger.debug("Screen is unlocked. Preparing RowTouchBarController...")
			touchBarDidWake()
		}
	}

	/// Displays asleep (`screensDidSleep` until `screensDidWake`) or the system asleep
	/// (`willSleep` until `didWake`). The two pairs are tracked apart.
	internal var isScreenAsleep: Bool { displaysAsleep || systemAsleep }
	private var displaysAsleep = false
	private var systemAsleep = false

	/// Sleep/wake observers on the workspace centre, kept apart from the lock subscriptions.
	private var sleepObservers: [NSObjectProtocol] = []
	/// Number of sleep/wake observers (zero under tests).
	internal var sleepObserverCount: Int { sleepObservers.count }
	private func startListeningForSleepNotifications() {
		let center = NSWorkspace.shared.notificationCenter
		let names = [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
					 NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification]
		sleepObservers = names.map { name in
			center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
				self?.sleepStateDidChange(name)
			}
		}
	}

	/// Applies one sleep/wake notification, then refreshes the row's activity.
	internal func sleepStateDidChange(_ name: Notification.Name) {
		switch name {
		case NSWorkspace.screensDidSleepNotification: displaysAsleep = true
		case NSWorkspace.screensDidWakeNotification: displaysAsleep = false
		case NSWorkspace.willSleepNotification: systemAsleep = true
		case NSWorkspace.didWakeNotification: systemAsleep = false
		default: return
		}
		refreshRowActivity()
	}

	/// Finds the Touch Bar's top-level view (in App/Private). Tests replace it.
	internal var topLevelTouchBarView: () -> NSView? = { PrivateAPI.topLevelTouchBarView }
	/// Runs a block later on the main queue. Tests replace it to run the retries by hand.
	internal var scheduleAfter: (TimeInterval, @escaping () -> Void) -> Void = { delay, block in
		async(after: delay, block)
	}
	/// After presenting, the top-level view may not exist yet: look again at these delays.
	static let availabilityRetryDelays: [TimeInterval] = [0.3, 1, 3]
	/// Last availability computed by `refreshRowActivity()`.
	private var isTouchBarAvailable = false
	/// Set after the last retry when the row is visible but the view never showed up:
	/// a ticking clock is cheap, a frozen one shows the wrong time.
	private var assumesTouchBarAvailable = false
	/// Bumped on every present, so retries from an earlier one do nothing.
	private var availabilityGeneration = 0

	/// Tells `RowActivity` whether anyone can see the row. All four inputs are read here, in one
	/// place. The Touch Bar view is only looked up for a visible row.
	internal func refreshRowActivity() {
		let rowVisible = isBarUp
		isTouchBarAvailable = rowVisible && (assumesTouchBarAvailable || topLevelTouchBarView() != nil)
		RowActivity.shared.update(rowVisible: rowVisible,
								  locked: isLocked,
								  screensAsleep: isScreenAsleep,
								  touchBarAvailable: isTouchBarAvailable)
	}

	/// Called by the row after every present (launch, wake, reload and the end of customization).
	internal func rowDidPresent() {
		availabilityGeneration += 1
		assumesTouchBarAvailable = false
		refreshRowActivity()
		let generation = availabilityGeneration
		let delays = AppController.availabilityRetryDelays
		for (index, delay) in delays.enumerated() {
			scheduleAfter(delay) { [weak self] in
				self?.retryAvailability(generation: generation, isLast: index == delays.count - 1)
			}
		}
	}

	private func retryAvailability(generation: Int, isLast: Bool) {
		guard generation == availabilityGeneration, isBarUp, !isTouchBarAvailable else {
			return
		}
		if isLast {
			assumesTouchBarAvailable = true
		}
		refreshRowActivity()
	}

	/// Set by double-Control; a wake or unlock must not undo it. In memory only: every launch starts visible.
	internal private(set) var isHiddenByUser = false

	/// Clears the hide without presenting (the test helper uses it between tests).
	internal func resetUserHidden() {
		isHiddenByUser = false
	}

	/// The undim swizzle and the unlock path call this instead of `prepareTouchBar()`.
	internal func touchBarDidWake() {
		guard !isHiddenByUser else {
			return
		}
		prepareTouchBar()
	}

	/// Setup
	internal func prepareTouchBar() {
		// The row is already up as it would be built: rebuilding only flashes it and, when the
		// modes differ, writes the mode twice (two ControlStrip kills). A controller pushed over
		// it (the lyrics view) counts as up, so a wake doesn't close it.
		if isBarUp, let row = rowController, row.presentedLayout == Preferences[.layoutStyle] as LayoutStyle {
			Roger.debug("RowTouchBarController is already visible with this layout.")
			return
		}
		// A wake can arrive while a row is up: dismiss it first, or its system modal is orphaned.
		if rowController != nil || navigationController != nil {
			tearDownTouchBar()
		}
		let row: RowTouchBarController = RowTouchBarController.load()
		rowController = row
		navigationController = PKTouchBarNavigationController(rootController: row)
		refreshRowActivity()
	}

	/// Launch: present the row unless the Touch Bar is idle-dimmed (#15). While dimmed the system
	/// hides the Control Strip, so the undim swizzle presents later instead.
	internal func prepareTouchBarAtLaunch(dfrStatus: () -> UInt32? = { PrivateAPI.touchBarStatus }) {
		guard TouchBarPresentationGate.canPresent(dfrStatus: dfrStatus()) else {
			// Not presenting yet: a mode left by a killed run would hide the Control Strip until then.
			if PresentationModeRecovery.savedOriginal != nil {
				PresentationModeRecovery.restore()
			}
			return
		}
		prepareTouchBar()
	}

	/// Dismiss
	internal func tearDownTouchBar() {
		navigationController?.dismiss()
		rowController = nil
		navigationController = nil
		assumesTouchBarAvailable = false
		refreshRowActivity()
	}

	/// Reload
	/// An explicit reload (Preferences, Widgets manager, menu, notification) shows the row, so it clears a user hide.
	@objc internal func reload(shouldReloadWidgets: Bool) {
		isHiddenByUser = false
		func _reload() {
			tearDownTouchBar()
			dsleep(0.1)
			prepareTouchBar()
		}
		if shouldReloadWidgets {
			reloadWidgets {
				_reload()
			}
		} else {
			_reload()
		}
	}
	
	/// Reload (widgets)
	@objc internal func reloadWidgets(_ completion: @escaping () -> Void) {
		WidgetsLoader().loadInstalledWidgets { [completion] _ in
			completion()
		}
	}
	
	/// Relaunch
	@objc internal func relaunch() {
		guard let relaunchPpath = Bundle.main.path(forResource: "Relaunch", ofType: nil) else {
			return
		}
		let task = Process()
		task.launchPath = relaunchPpath
		task.arguments  = ["\(ProcessInfo.processInfo.processIdentifier)"]
		task.launch()
	}

	/// Toggle
	@objc internal func toggleVisibility() {
		if isBarUp {
			isHiddenByUser = true
			tearDownTouchBar()
		} else if canPresentRow {
			isHiddenByUser = false
			prepareTouchBar()
		} else {
			// Locked or idle-dimmed: the row is down and presenting now fails (locked) or shows it
			// without the Control Strip (dimmed, #15). Flip the wanted state; unlock or undim applies it.
			isHiddenByUser.toggle()
			if isHiddenByUser {
				tearDownTouchBar()
			}
		}
	}

	/// Whether the row can be presented now: not locked, and the Touch Bar not idle-dimmed.
	internal var canPresentRow: Bool {
		return !isLocked && TouchBarPresentationGate.canPresent(dfrStatus: dfrStatus())
	}
	
	/// Blank Touch Bar
	internal func showEmptyTouchBarController(with state: EmptyTouchBarController.State) -> EmptyTouchBarController {
		let controller: EmptyTouchBarController = EmptyTouchBarController.load()
		controller.state = state
		controller.pushOnMainNavigationController()
		return controller
	}
	
	/// Register for internal notifications
	private func registerForInternalNotifications() {
		NotificationCenter.default.addObserver(self, selector: #selector(didReceiveReloadNotification(_:)), name: .shouldReloadRow, object: nil)
	}

	/// Preferences post `.shouldReloadRow` after a change that needs the row rebuilt.
	/// The observer receives the `Notification`, so it can't call `reload(shouldReloadWidgets:)` directly.
	@objc private func didReceiveReloadNotification(_ notification: Notification) {
		reload(shouldReloadWidgets: true)
	}

	/// Register double `ctrl` hotkey
	private func registerDoubleControlHotKey() {
		doubleCtrlHotKey = HotKey(key: .control, double: true, target: self, selector: #selector(toggleVisibility))
	}
	
	// MARK: Show messages panel to inform users about certain situations
	internal func showMessagePanelWith(
		error: Error? = nil,
		title: String? = nil,
		message: String? = nil,
		style: NSAlert.Style = .informational,
		actions: [MessageAction] = []
	) {
		precondition(actions.count <= 4, "Invalid alert actions count. `NSAlert` can only have a maximum of 3 buttons other than `cancel`")
		precondition(actions.filter({ $0.key == .esc }).count <= 1, "Invalid number of `cancel` actions. Only one is allowed.")
		let alert = NSAlert()
		alert.messageText = title ?? "alert.title.default".localized
		alert.informativeText = message ?? "alert.message.default".localized
		alert.alertStyle = style
        var actionsList = actions
		if actionsList.isEmpty {
			let cancel = alert.addButton(withTitle: "general.action.cancel".localized)
			cancel.keyEquivalent = MessageAction.Key.esc.rawValue
            actionsList = [MessageAction(title: cancel.title)]
		} else {
            actionsList.forEach({
				let button = alert.addButton(withTitle: $0.title)
				button.keyEquivalent = $0.key.rawValue
			})
		}
		NSApp.activate(ignoringOtherApps: true)
		defer {
			NSApp.deactivate()
		}
		switch alert.runModal() {
		case .alertFirstButtonReturn:
            actionsList[0].action?()
		case .alertSecondButtonReturn:
            actionsList[1].action?()
		case .alertThirdButtonReturn:
            actionsList[2].action?()
		default:
			return
		}
	}
	
	// MARK: Open controller
	internal func openController(_ controller: NSViewController) {
		windowController?.close()
		let window = makeWindow(for: controller)
		windowController = NSWindowController(window: window)
		windowController?.showWindow(self)
	}

	/// The window for Preferences or the Widgets manager, in the look: dark, no system title
	/// (the controller draws its own in Silkscreen), not resizable. Not shown.
	internal func makeWindow(for controller: NSViewController) -> NSWindow {
		let window = NSWindow(contentViewController: controller)
		window.delegate = self
		window.title = controller.title ?? ""
		window.miniwindowTitle = controller.title
		window.titleVisibility = .hidden
		window.titlebarAppearsTransparent = true
		// The content runs under the transparent title bar, at the controller's own size.
		let size = controller.view.frame.size
		window.styleMask.insert(.fullSizeContentView)
		window.setContentSize(size)
		window.isReleasedWhenClosed = true
		window.styleMask.remove(.resizable)
		LookStyle.window(window)
		return window
	}

	/// Opens the Widgets manager window with the given widget selected (the first one when `nil` or unknown).
	internal func openWidgetsManager(selecting identifier: String?) {
		let controller = WidgetsManagerViewController()
		controller.initialSelection = identifier
		openController(controller)
	}

}

extension AppController: NSWindowDelegate {
	func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else {
            return
        }
        switch window.contentViewController {
        case is DebugConsoleViewController:
            debugConsoleController = nil
        default:
            windowController = nil
        }
	}
}

// MARK: Customization menu
extension AppController: NSTouchBarDelegate {
	
	/// Open customization menu
	@objc internal func openRowCustomizationPalette() {
		guard let controller = rowController else {
			return
		}
		// Customize edits the row: the lyrics view pushed over it goes first.
		LyricsTouchBarController.current?.dismiss()
		controller.minimize()
		NSApp.touchBar = makeTouchBar()
		addCustomizationObservers()
		async(after: 0.375) {
			NSApp.toggleTouchBarCustomizationPalette(self)
		}
	}
	
	@objc internal func openControlStripCustomizationPalette() {
        PrivateAPI.toggleControlStripPalette()
	}
	
	override func makeTouchBar() -> NSTouchBar? {
		guard let controller = rowController else {
			return nil
		}
		let touchBar = NSTouchBar()
		touchBar.delegate = self
		touchBar.customizationIdentifier = .row
		touchBar.customizationAllowedItemIdentifiers = controller.allowedCustomizationIdentifiers
		return touchBar
	}
	
	func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
		guard let item = rowController?.touchBar?.item(forIdentifier: identifier) else {
			Roger.error("Can't find `NSTouchBarItem` for given identifier: `\(identifier)`")
			return nil
		}
		guard let widget = item as? PKWidgetTouchBarItem else {
			return item
		}
		let widgetItem = NSCustomTouchBarItem(identifier: identifier)
		widgetItem.view = PrivateAPI.customizationPaletteView(for: widget)
		widgetItem.customizationLabel = widget.customizationLabel
		return widgetItem
	}
	
	private func addCustomizationObservers() {
		NotificationCenter.default.addObserver(self,
											   selector: #selector(didExitCustomization(_:)),
											   name: NSNotification.Name("NSTouchBarDidExitCustomization"),
											   object: nil)
	}
	
	private func removeCustomizationObservers() {
		NotificationCenter.default.removeObserver(self,
												  name: NSNotification.Name("NSTouchBarDidExitCustomization"),
												  object: nil)
	}
	
	@objc private func didExitCustomization(_ sender: Any?) {
		NSApp.touchBar = nil
		rowController?.present()
		// On the next turn, so AppKit has saved the row's `CurrentItems` first.
		DispatchQueue.main.async {
			NotificationCenter.default.post(name: .rowItemsDidChange, object: nil)
		}
	}
	
}

// MARK: Debug console
extension AppController {
    internal func showDebugConsole() {
        let windowController: NSWindowController
        let window: NSWindow
        if let current = debugConsoleController, let currentWindow = current.window {
            windowController = current
            window = currentWindow
        } else {
            window = makeDebugConsoleWindow(for: DebugConsoleViewController())
            windowController = NSWindowController(window: window)
            debugConsoleController = windowController
        }
        windowController.showWindow(self)
        window.delegate = self
        window.orderFrontRegardless()
    }

    /// The console's window in the look: the title is hidden and the bar transparent, so
    /// the controller's Silkscreen title shows below the traffic lights. `title` stays set
    /// for accessibility and Mission Control. Not shown.
    internal func makeDebugConsoleWindow(for controller: DebugConsoleViewController) -> NSWindow {
        let window = NSWindow(contentViewController: controller)
        window.title = controller.title ?? ""
        window.miniwindowTitle = controller.title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        let size = controller.view.frame.size
        window.styleMask.insert(.fullSizeContentView)
        window.setContentSize(size)
        window.isReleasedWhenClosed = true
        window.level = .normal
        LookStyle.window(window)
        return window
    }
}
// swiftlint:enable file_length
