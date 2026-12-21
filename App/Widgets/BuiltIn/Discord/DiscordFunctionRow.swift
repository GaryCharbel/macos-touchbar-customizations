//
//  DiscordFunctionRow.swift
//  Touchbar Customizations
//
//  Follows the mute and deafen buttons Discord puts on the Touch Bar.
//  Event-driven: an AX observer on Discord's process triggers a re-read. A 5 s
//  fallback re-read runs only while the row is active and Discord runs. Nothing is
//  read without Accessibility, and reads run off the main thread.
//

import AppKit
import ApplicationServices
import Combine

/// Finds the running Discord processes and says when Discord launches or quits.
protocol DiscordProcessFinding {
	func runningDiscordPIDs() -> [pid_t]
	/// Calls `onChange` on the main thread whenever a Discord process launches or quits.
	func observeLaunchesAndQuits(_ onChange: @escaping () -> Void) -> AnyCancellable
	/// Calls `onChange` on the main thread whenever Discord takes or leaves the front
	/// (its function row can be refilled then without any AX notification).
	func observeActivation(_ onChange: @escaping () -> Void) -> AnyCancellable
}

/// `NSWorkspace` launch and terminate notifications for bundle id `com.hnc.Discord`.
final class WorkspaceDiscordProcesses: DiscordProcessFinding {

	static let bundleIdentifier = "com.hnc.Discord"

	private let notificationCenter: NotificationCenter
	/// The front app's bundle id when observing starts, so the first switch away from
	/// Discord is noticed. Nil under XCTest by default: nothing real is asked.
	private let frontmostBundleIdentifier: () -> String?

	init(notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
		 frontmostBundleIdentifier: @escaping () -> String? = {
			AppDelegate.isRunningTests ? nil : NSWorkspace.shared.frontmostApplication?.bundleIdentifier
		 }) {
		self.notificationCenter = notificationCenter
		self.frontmostBundleIdentifier = frontmostBundleIdentifier
	}

	/// The app's finder; under XCTest it uses a private centre, so nothing real arrives.
	static func makeDefault() -> DiscordProcessFinding {
		return WorkspaceDiscordProcesses(notificationCenter: AppDelegate.isRunningTests ? NotificationCenter()
										 : NSWorkspace.shared.notificationCenter)
	}

	func runningDiscordPIDs() -> [pid_t] {
		guard !AppDelegate.isRunningTests else {
			return []
		}
		return NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier)
			.filter { !$0.isTerminated }
			.map { $0.processIdentifier }
	}

	func observeLaunchesAndQuits(_ onChange: @escaping () -> Void) -> AnyCancellable {
		let tokens = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
			.map { name in
				notificationCenter.addObserver(forName: name, object: nil, queue: .main) { note in
					let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
					if app?.bundleIdentifier == Self.bundleIdentifier {
						onChange()
					}
				}
			}
		let center = notificationCenter
		return AnyCancellable {
			tokens.forEach { center.removeObserver($0) }
		}
	}

	func observeActivation(_ onChange: @escaping () -> Void) -> AnyCancellable {
		var lastFrontWasDiscord = frontmostBundleIdentifier() == Self.bundleIdentifier
		let token = notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
												   object: nil, queue: .main) { note in
			let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
			let isDiscord = app?.bundleIdentifier == Self.bundleIdentifier
			let changed = isDiscord || lastFrontWasDiscord
			lastFrontWasDiscord = isDiscord
			if changed {
				onChange()
			}
		}
		let center = notificationCenter
		return AnyCancellable {
			center.removeObserver(token)
		}
	}

}

/// Main thread only.
final class DiscordFunctionRow {

	/// Fallback re-read interval, only while the row is active and Discord runs.
	static let pollIntervalMs = 5_000
	/// A row that vanishes mid-call is "unknown" this long before it means "not in a call"
	/// (Discord's row can read blank or empty for a moment while it comes to the front).
	static let missingRowGraceMs = 1_000
	/// The shortest gap between two event-driven reads (Discord's windows can post bursts).
	static let minReadGapMs = 250

	private(set) var state: DiscordVoiceState = .notInCall {
		didSet {
			if state != oldValue {
				onChange?(state)
			}
		}
	}
	var onChange: ((DiscordVoiceState) -> Void)?
	/// Called on the main thread when a Discord process launches or quits, so the owner can
	/// re-check whether Discord is installed (no timer needed).
	var onProcessesChanged: (() -> Void)?

	/// Whether the widget is on the row. False until the widget sets it: an instance that is
	/// off the row (the customisation palette, an old row during a reload) never attaches an
	/// observer or polls.
	var isOnRow = false {
		didSet {
			if isOnRow != oldValue {
				refreshProcesses()
			}
		}
	}

	private let reader: AXReading
	private let workspace: DiscordProcessFinding
	private let activity: RowActivity
	private let scheduler: BuddyScheduling
	private let readQueue: DispatchQueue?

	private var pids: [pid_t] = []
	private var buttons: [AXButtonRef] = []
	private var observers: [AnyCancellable] = []
	private var launchToken: AnyCancellable?
	private var activationToken: AnyCancellable?
	private var activityToken: NSObjectProtocol?
	private var pendingRead: Cancellable?
	private var poll: Cancellable?
	private var grace: Cancellable?
	private var graceElapsed = false
	/// When the observer last forwarded a change (scheduler seconds).
	private var lastNotificationAt: TimeInterval?
	/// When the last read started (scheduler milliseconds).
	private var lastReadMs: Int?
	/// Bumped whenever reads in flight must be dropped (Discord quit, a newer read).
	private var generation = 0

	/// `readQueue` nil reads synchronously (tests); otherwise reads run on it and the
	/// result comes back to the main thread.
	init(reader: AXReading, workspace: DiscordProcessFinding, activity: RowActivity, scheduler: BuddyScheduling,
		 readQueue: DispatchQueue? = DispatchQueue(label: "com.garycharbel.touchbar-customizations.discord-ax",
												   qos: .utility)) {
		self.reader = reader
		self.workspace = workspace
		self.activity = activity
		self.scheduler = scheduler
		self.readQueue = readQueue
		launchToken = workspace.observeLaunchesAndQuits { [weak self] in
			self?.refreshProcesses()
			self?.onProcessesChanged?()
		}
		activationToken = workspace.observeActivation { [weak self] in
			guard let self, !self.pids.isEmpty, self.activity.isActive else {
				return
			}
			self.lastReadMs = nil
			self.scheduleRead()
		}
		activityToken = activity.notificationCenter.addObserver(forName: .rowActivityDidChange, object: activity,
																 queue: nil) { [weak self] _ in
			self?.activityChanged()
		}
		refreshProcesses()
	}

	deinit {
		if let activityToken {
			activity.notificationCenter.removeObserver(activityToken)
		}
		observers.forEach { $0.cancel() }
		pendingRead?.cancel()
		poll?.cancel()
		grace?.cancel()
	}

	/// AX observers attached now (one per Discord process).
	var observerCount: Int {
		return observers.count
	}

	/// Whether the 5 s fallback re-read is scheduled.
	var isPolling: Bool {
		return poll != nil
	}

	/// The button for `kind`, only when exactly one button carries one of that kind's two
	/// exact labels. Never `Disconnect`, the camera or anything unrecognised.
	func button(_ kind: DiscordButtonKind) -> AXButtonRef? {
		let hits = buttons.filter { kind.labels.contains($0.description) }
		return hits.count == 1 ? hits[0] : nil
	}

	// MARK: Processes

	private func refreshProcesses() {
		let running = isOnRow ? workspace.runningDiscordPIDs() : []
		guard !running.isEmpty else {
			stop()
			return
		}
		if running != pids {
			// A read of the old processes still in flight must not land.
			generation += 1
			observers.forEach { $0.cancel() }
			observers = []
			lastNotificationAt = nil
			// The old process's buttons are gone; the state waits for the next read.
			buttons = []
			pids = running
		}
		attachIfTrusted()
		updatePolling()
	}

	/// Observes and reads only with Accessibility; without it nothing is asked of Discord.
	private func attachIfTrusted() {
		guard !pids.isEmpty, reader.isTrusted() else {
			return
		}
		if observers.isEmpty {
			observers = pids.compactMap { pid in
				reader.observe(pid: pid) { [weak self] name in
					guard let self else {
						return
					}
					// Discord's other windows come and go all the time; a destroyed element
					// matters only while a call's buttons could be the one destroyed.
					if name == (kAXUIElementDestroyedNotification as String) && !self.state.inCall {
						return
					}
					// Nothing is read while the row is hidden or the screen is locked; the
					// return to active does one read.
					guard self.activity.isActive else {
						return
					}
					self.lastNotificationAt = self.scheduler.now()
					self.scheduleRead()
				}
			}
		}
		scheduleRead()
	}

	private func stop() {
		generation += 1
		pids = []
		observers.forEach { $0.cancel() }
		observers = []
		lastNotificationAt = nil
		pendingRead?.cancel()
		pendingRead = nil
		poll?.cancel()
		poll = nil
		grace?.cancel()
		grace = nil
		graceElapsed = false
		buttons = []
		state = .notInCall
	}

	// MARK: Polling

	private func activityChanged() {
		if activity.isActive {
			attachIfTrusted()
		} else {
			pendingRead?.cancel()
			pendingRead = nil
			// A read already in flight must not land.
			generation += 1
		}
		updatePolling()
	}

	private func updatePolling() {
		if activity.isActive && !pids.isEmpty {
			if poll == nil {
				schedulePoll()
			}
		} else {
			poll?.cancel()
			poll = nil
		}
	}

	private func schedulePoll() {
		poll = scheduler.after(Self.pollIntervalMs) { [weak self] in
			guard let self else {
				return
			}
			self.poll = nil
			guard self.activity.isActive, !self.pids.isEmpty else {
				return
			}
			// The permission can be switched off at any time: notice it here, every tick,
			// even while the observer is busy.
			if !self.reader.isTrusted() {
				self.accessibilityRevoked()
			} else if self.observers.isEmpty {
				self.attachIfTrusted()
			} else if !self.observerIsBusy {
				self.read()
			}
			self.schedulePoll()
		}
	}

	/// Without Accessibility nothing of Discord's can be read or pressed: drop the
	/// observers and the buttons, and show no call. The poll keeps running, so the next
	/// tick with the permission back attaches again.
	private func accessibilityRevoked() {
		generation += 1
		observers.forEach { $0.cancel() }
		observers = []
		lastNotificationAt = nil
		pendingRead?.cancel()
		pendingRead = nil
		grace?.cancel()
		grace = nil
		graceElapsed = false
		buttons = []
		state = .notInCall
	}

	/// No polling while the observer works. A change forwarded within the last
	/// poll interval means the observer is alive, so the fallback read is skipped.
	private var observerIsBusy: Bool {
		guard let last = lastNotificationAt else {
			return false
		}
		return scheduler.now() - last < TimeInterval(Self.pollIntervalMs) / 1000
	}

	// MARK: Reading

	/// Coalesces requests into one read, at least `minReadGapMs` after the last read
	/// (trailing edge: a burst inside the gap becomes one read once the gap has passed).
	private func scheduleRead() {
		// Nothing is read while the row is hidden or the screen is locked.
		guard activity.isActive, pendingRead == nil else {
			return
		}
		let delay = lastReadMs.map { max(0, $0 + Self.minReadGapMs - nowMs) } ?? 0
		pendingRead = scheduler.after(delay) { [weak self] in
			self?.pendingRead = nil
			self?.read()
		}
	}

	private func read() {
		guard !pids.isEmpty, reader.isTrusted() else {
			return
		}
		generation += 1
		lastReadMs = nowMs
		let expected = generation
		let pids = self.pids
		let reader = self.reader
		let work: () -> [AXButtonRef] = {
			for pid in pids {
				let found = reader.functionRowButtons(pid: pid)
				if !found.isEmpty {
					return found
				}
			}
			return []
		}
		guard let readQueue else {
			apply(work())
			return
		}
		readQueue.async {
			let found = work()
			DispatchQueue.main.async { [weak self] in
				guard let self, self.generation == expected else {
					return
				}
				self.apply(found)
			}
		}
	}

	private var nowMs: Int {
		return Int((scheduler.now() * 1000).rounded())
	}

	private func apply(_ found: [AXButtonRef]) {
		let parsed = DiscordVoiceState.parse(labels: found.map { $0.description }, wasInCall: state.inCall)
		// A call row that vanishes, or loses Disconnect while Discord refills it, ends the
		// call only after the grace.
		if state.inCall && !parsed.inCall && !graceElapsed {
			if grace == nil {
				state = .unknown
				buttons = []
				grace = scheduler.after(Self.missingRowGraceMs) { [weak self] in
					self?.grace = nil
					self?.graceElapsed = true
					// While the row is inactive nothing is read; the activation read
					// settles the state with the grace already elapsed.
					if self?.activity.isActive == true {
						self?.read()
					}
				}
			}
			return
		}
		grace?.cancel()
		grace = nil
		graceElapsed = false
		buttons = found
		state = parsed
	}

}
