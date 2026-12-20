//
//  DiscordUnreadBadge.swift
//  Touchbar Customizations
//
//  Discord's unread badge, read from its Dock item's `AXStatusLabel`.
//  The Dock posts no change notifications for it, so it is polled every 5 s, only
//  while the row is active, the widget is on the row and Discord runs. Reads run off
//  the main thread with a timeout. Public ApplicationServices API; nothing here reads
//  Discord's files.
//

import AppKit
import ApplicationServices
import Combine

/// What Discord's Dock badge says.
enum DiscordBadge: Equatable {
	case none
	/// Discord's dot: unread messages, no mentions.
	case unread
	case mentions(Int)

	/// Nil or empty → `.none`; `•` → `.unread`; a positive integer, or a capped count such
	/// as `99+`, → `.mentions(n)`; anything else → `.unread`. Whitespace is trimmed.
	static func parse(_ label: String?) -> DiscordBadge {
		guard let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
			return .none
		}
		let digits = trimmed.hasSuffix("+") ? String(trimmed.dropLast()) : trimmed
		if digits.allSatisfy({ $0.isASCII && $0.isNumber }), let count = Int(digits), count > 0 {
			return .mentions(count)
		}
		return .unread
	}

	/// The digits to draw: nil for no badge and for the dot, `9+` above 9.
	var text: String? {
		switch self {
		case .none, .unread:
			return nil
		case .mentions(let count):
			return count > 9 ? "9+" : String(count)
		}
	}
}

/// The Dock's item for Discord.
struct DockItemRef {
	let element: AnyObject
}

/// One read of a Dock item's status label.
enum DockLabelRead: Equatable {
	/// The item answered; nil when it shows no badge.
	case label(String?)
	/// The item no longer answers (Dock restarted, item removed, timeout): find it again.
	case gone
}

protocol DockBadgeReading {
	/// Whether the app holds the Accessibility permission. Never prompts.
	func isTrusted() -> Bool
	/// Discord's item in the Dock, or nil when it is not there. Safe off the main thread.
	func findDiscordDockItem() -> DockItemRef?
	/// The item's `AXStatusLabel`. Safe off the main thread.
	func statusLabel(of item: DockItemRef) -> DockLabelRead
	/// Calls `onDestroyed` on the main thread when the Dock destroys the item. Nil when the
	/// observer can't be created. Safe off the main thread; cancel to remove it.
	func observeDestroyed(_ item: DockItemRef, _ onDestroyed: @escaping () -> Void) -> AnyCancellable?
}

final class LiveDockBadgeReader: DockBadgeReading {

	/// The app's reader; under XCTest an inert one, so tests never read the real Dock.
	static func makeDefault() -> DockBadgeReading {
		return AppDelegate.isRunningTests ? InertDockBadgeReader() : LiveDockBadgeReader()
	}

	static let dockBundleIdentifier = "com.apple.dock"
	static let applicationDockItemSubrole = "AXApplicationDockItem"
	static let statusLabelAttribute = "AXStatusLabel"

	/// Discord's Dock item: an application item titled `Discord`, or one whose URL ends in
	/// `Discord.app` (the Dock shows the launcher's URL, research 2026-12-19).
	static func isDiscordDockItem(subrole: String?, title: String?, url: URL?) -> Bool {
		guard subrole == applicationDockItemSubrole else {
			return false
		}
		return title == "Discord" || url?.lastPathComponent == "Discord.app"
	}

	/// Removes observers off the main thread (removal messages the Dock).
	private static let cleanupQueue = DispatchQueue(label: "com.garycharbel.touchbar-customizations.dock-badge-cleanup",
													qos: .utility)

	func isTrusted() -> Bool {
		return AXIsProcessTrusted()
	}

	func findDiscordDockItem() -> DockItemRef? {
		guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: Self.dockBundleIdentifier)
			.first(where: { !$0.isTerminated }) else {
			return nil
		}
		let app = AXUIElementCreateApplication(dock.processIdentifier)
		AXUIElementSetMessagingTimeout(app, LiveAXReader.messagingTimeout)
		for list in Self.elements(app, kAXChildrenAttribute) where Self.value(list, kAXRoleAttribute) as? String == kAXListRole {
			for item in Self.elements(list, kAXChildrenAttribute) {
				let url = Self.value(item, kAXURLAttribute) as? URL
				if Self.isDiscordDockItem(subrole: Self.value(item, kAXSubroleAttribute) as? String,
										  title: Self.value(item, kAXTitleAttribute) as? String, url: url) {
					return DockItemRef(element: item)
				}
			}
		}
		return nil
	}

	func statusLabel(of item: DockItemRef) -> DockLabelRead {
		guard let element = Self.axElement(item.element) else {
			return .gone
		}
		AXUIElementSetMessagingTimeout(element, LiveAXReader.messagingTimeout)
		var value: AnyObject?
		switch AXUIElementCopyAttributeValue(element, Self.statusLabelAttribute as CFString, &value) {
		case .success:
			return .label(value as? String)
		case .noValue, .attributeUnsupported:
			// A nil or absent label is the normal "nothing unread" state: the item is still
			// there, so it must not trigger a re-find.
			return .label(nil)
		default:
			// Only a failed AX read (invalid element, timeout, Dock gone) means "find again".
			return .gone
		}
	}

	func observeDestroyed(_ item: DockItemRef, _ onDestroyed: @escaping () -> Void) -> AnyCancellable? {
		guard let element = Self.axElement(item.element) else {
			return nil
		}
		var pid: pid_t = 0
		guard AXUIElementGetPid(element, &pid) == .success else {
			return nil
		}
		var created: AXObserver?
		let callback: AXObserverCallback = { _, _, _, refcon in
			guard let refcon else {
				return
			}
			Unmanaged<DestroyedBox>.fromOpaque(refcon).takeUnretainedValue().fire()
		}
		guard AXObserverCreate(pid, callback, &created) == .success, let observer = created else {
			return nil
		}
		let box = DestroyedBox(onDestroyed)
		let refcon = Unmanaged.passUnretained(box).toOpaque()
		let name = kAXUIElementDestroyedNotification as CFString
		guard AXObserverAddNotification(observer, element, name, refcon) == .success else {
			return nil
		}
		let source = AXObserverGetRunLoopSource(observer)
		CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
		return AnyCancellable {
			box.isCancelled = true
			CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
			Self.cleanupQueue.async {
				_ = AXObserverRemoveNotification(observer, element, name)
				// Keeps the box alive until the observer is gone.
				withExtendedLifetime(box) {}
			}
		}
	}

	// MARK: Attribute helpers

	private static func axElement(_ object: AnyObject) -> AXUIElement? {
		guard CFGetTypeID(object) == AXUIElementGetTypeID() else {
			return nil
		}
		return unsafeBitCast(object, to: AXUIElement.self)
	}

	private static func value(_ element: AXUIElement, _ name: String) -> AnyObject? {
		var value: AnyObject?
		guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
			return nil
		}
		return value
	}

	private static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
		guard let array = value(element, name) as? [AnyObject] else {
			return []
		}
		// Every element gets the timeout before it is asked anything.
		return array.compactMap { item in
			guard let element = axElement(item) else {
				return nil
			}
			AXUIElementSetMessagingTimeout(element, LiveAXReader.messagingTimeout)
			return element
		}
	}

}

/// Holds a destroyed-observer's closure for the C callback. The callback runs on the main
/// run loop, where it is also cancelled.
private final class DestroyedBox {
	let onDestroyed: () -> Void
	var isCancelled = false
	init(_ onDestroyed: @escaping () -> Void) {
		self.onDestroyed = onDestroyed
	}
	func fire() {
		if !isCancelled {
			onDestroyed()
		}
	}
}

/// Under XCTest: no permission, no Dock, nothing observed.
final class InertDockBadgeReader: DockBadgeReading {
	func isTrusted() -> Bool { false }
	func findDiscordDockItem() -> DockItemRef? { nil }
	func statusLabel(of item: DockItemRef) -> DockLabelRead { .gone }
	func observeDestroyed(_ item: DockItemRef, _ onDestroyed: @escaping () -> Void) -> AnyCancellable? { nil }
}

/// Main thread only.
final class DiscordUnreadBadge {

	private(set) var badge: DiscordBadge = .none {
		didSet {
			if badge != oldValue {
				onChange?(badge)
			}
		}
	}
	var onChange: ((DiscordBadge) -> Void)?

	/// Whether the widget is on the row. False until the widget sets it, so nothing polls
	/// by accident; the widget clears it again when it leaves.
	var isOnRow = false {
		didSet {
			if isOnRow != oldValue {
				updatePolling()
			}
		}
	}

	private let reader: DockBadgeReading
	private let activity: RowActivity
	private let scheduler: BuddyScheduling
	private let workspace: DiscordProcessFinding
	private let intervalMs: Int
	private let readQueue: DispatchQueue?

	private var discordRunning = false
	private var item: DockItemRef?
	private var destroyedToken: AnyCancellable?
	private var launchToken: AnyCancellable?
	private var activityToken: NSObjectProtocol?
	private var poll: Cancellable?
	/// A read is on the read queue; polls skip until it is done or dropped.
	private var readInFlight = false
	/// Bumped whenever reads in flight must be dropped.
	private var generation = 0

	/// `readQueue` nil reads synchronously (tests); otherwise reads run on it and the
	/// result comes back to the main thread.
	init(reader: DockBadgeReading, activity: RowActivity, scheduler: BuddyScheduling, intervalMs: Int = 5000,
		 workspace: DiscordProcessFinding = WorkspaceDiscordProcesses.makeDefault(),
		 readQueue: DispatchQueue? = DispatchQueue(label: "com.garycharbel.touchbar-customizations.dock-badge",
												   qos: .utility)) {
		self.reader = reader
		self.activity = activity
		self.scheduler = scheduler
		self.intervalMs = intervalMs
		self.workspace = workspace
		self.readQueue = readQueue
		launchToken = workspace.observeLaunchesAndQuits { [weak self] in
			self?.refreshProcesses()
		}
		activityToken = activity.notificationCenter.addObserver(forName: .rowActivityDidChange, object: activity,
																 queue: nil) { [weak self] _ in
			self?.updatePolling()
		}
		refreshProcesses()
	}

	deinit {
		if let activityToken {
			activity.notificationCenter.removeObserver(activityToken)
		}
		poll?.cancel()
		destroyedToken?.cancel()
	}

	// MARK: Polling

	private var shouldPoll: Bool {
		return activity.isActive && isOnRow && discordRunning
	}

	private func refreshProcesses() {
		let running = !workspace.runningDiscordPIDs().isEmpty
		guard running != discordRunning else {
			return
		}
		discordRunning = running
		if !running {
			forgetItem()
			badge = .none
		}
		updatePolling()
	}

	private func updatePolling() {
		if shouldPoll {
			if poll == nil {
				schedulePoll(after: 0)
			}
		} else {
			poll?.cancel()
			poll = nil
			generation += 1
			readInFlight = false
		}
	}

	private func schedulePoll(after ms: Int) {
		poll = scheduler.after(ms) { [weak self] in
			guard let self else {
				return
			}
			self.poll = nil
			guard self.shouldPoll else {
				return
			}
			self.read()
			self.schedulePoll(after: self.intervalMs)
		}
	}

	private func forgetItem() {
		generation += 1
		readInFlight = false
		item = nil
		destroyedToken?.cancel()
		destroyedToken = nil
	}

	private func itemDestroyed() {
		// Found again at the next poll.
		forgetItem()
	}

	// MARK: Reading

	private struct ReadResult {
		/// The item now in use, nil when Discord is not in the Dock.
		let item: DockItemRef?
		/// The observer for a newly found item.
		let destroyedToken: AnyCancellable?
		let isNewItem: Bool
		let badge: DiscordBadge
	}

	private func read() {
		guard !readInFlight else {
			return
		}
		guard reader.isTrusted() else {
			forgetItem()
			badge = .none
			return
		}
		readInFlight = true
		generation += 1
		let expected = generation
		let reader = self.reader
		let known = item
		let onDestroyed: () -> Void = { [weak self] in
			self?.itemDestroyed()
		}
		let work: () -> ReadResult = {
			if let known, case .label(let label) = reader.statusLabel(of: known) {
				return ReadResult(item: known, destroyedToken: nil, isNewItem: false, badge: .parse(label))
			}
			guard let found = reader.findDiscordDockItem(),
				  case .label(let label) = reader.statusLabel(of: found) else {
				return ReadResult(item: nil, destroyedToken: nil, isNewItem: true, badge: .none)
			}
			return ReadResult(item: found, destroyedToken: reader.observeDestroyed(found, onDestroyed),
							  isNewItem: true, badge: .parse(label))
		}
		guard let readQueue else {
			apply(work(), expected: expected)
			return
		}
		readQueue.async {
			let result = work()
			DispatchQueue.main.async { [weak self] in
				guard let self else {
					result.destroyedToken?.cancel()
					return
				}
				self.apply(result, expected: expected)
			}
		}
	}

	private func apply(_ result: ReadResult, expected: Int) {
		guard generation == expected else {
			// Dropped: whoever bumped the generation already cleared `readInFlight`.
			result.destroyedToken?.cancel()
			return
		}
		readInFlight = false
		if result.isNewItem {
			destroyedToken?.cancel()
			destroyedToken = result.destroyedToken
			item = result.item
		}
		badge = result.badge
	}

}
