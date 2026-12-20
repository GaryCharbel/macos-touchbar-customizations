//
//  FakeAXReader.swift
//  AppTests
//
//  Stand-ins for Accessibility and the running Discord processes, so the Discord
//  tests never touch the real Discord, the Dock or the Accessibility permission.
//

import ApplicationServices
import Combine
import Foundation
@testable import TouchbarCustomizations

final class FakeAXReader: AXReading {

	/// What `isTrusted()` returns.
	var trusted = true
	/// The function-row button descriptions each pid shows.
	var rows: [pid_t: [String]] = [:]
	/// When set, every read waits on it first (to hold a read in flight off the main thread).
	var readGate: DispatchSemaphore?

	/// `observe` returns nil, as the live reader does when no notification registers.
	var observeFails = false
	private(set) var trustChecks = 0
	private(set) var readCount = 0
	private(set) var observeCount = 0
	private(set) var pressed: [String] = []

	private var observers: [Int: (pid: pid_t, onChange: (String) -> Void)] = [:]
	private var nextID = 0

	/// Observers registered and not yet cancelled.
	var activeObserverCount: Int { observers.count }

	func isTrusted() -> Bool {
		trustChecks += 1
		return trusted
	}

	func functionRowButtons(pid: pid_t) -> [AXButtonRef] {
		readGate?.wait()
		readCount += 1
		return (rows[pid] ?? []).map { AXButtonRef(description: $0, element: NSObject()) }
	}

	func observe(pid: pid_t, _ onChange: @escaping (String) -> Void) -> AnyCancellable? {
		observeCount += 1
		if observeFails {
			return nil
		}
		let id = nextID
		nextID += 1
		observers[id] = (pid, onChange)
		return AnyCancellable { [weak self] in
			self?.observers[id] = nil
		}
	}

	/// Labels that change on screen just before a press of the button showing them, so
	/// the press must be refused (the live reader re-reads the description first).
	var labelsChangingBeforePress: Set<String> = []
	private(set) var pressAttempts = 0

	func press(_ button: AXButtonRef) -> Bool {
		pressAttempts += 1
		guard !labelsChangingBeforePress.contains(button.description) else {
			return false
		}
		pressed.append(button.description)
		return true
	}

	/// Delivers an AX notification for an element with `role`, filtered exactly as the
	/// live reader filters it.
	func emit(pid: pid_t, notification: String = kAXValueChangedNotification, role: String?) {
		guard LiveAXReader.forwardsNotification(notification, role: role) else {
			return
		}
		for observer in observers.values where observer.pid == pid {
			observer.onChange(notification)
		}
	}

}

final class FakeDiscordProcesses: DiscordProcessFinding {

	var pids: [pid_t] = []
	private var handlers: [Int: () -> Void] = [:]
	private var nextID = 0

	func runningDiscordPIDs() -> [pid_t] {
		return pids
	}

	func observeLaunchesAndQuits(_ onChange: @escaping () -> Void) -> AnyCancellable {
		let id = nextID
		nextID += 1
		handlers[id] = onChange
		return AnyCancellable { [weak self] in
			self?.handlers[id] = nil
		}
	}

	private var activationHandlers: [Int: () -> Void] = [:]

	func observeActivation(_ onChange: @escaping () -> Void) -> AnyCancellable {
		let id = nextID
		nextID += 1
		activationHandlers[id] = onChange
		return AnyCancellable { [weak self] in
			self?.activationHandlers[id] = nil
		}
	}

	/// Discord took or left the front.
	func emitActivation() {
		activationHandlers.values.forEach { $0() }
	}

	func launch(_ pid: pid_t) {
		pids.append(pid)
		handlers.values.forEach { $0() }
	}

	/// Discord restarted under new pids.
	func replace(with pids: [pid_t]) {
		self.pids = pids
		handlers.values.forEach { $0() }
	}

	func quitAll() {
		pids = []
		handlers.values.forEach { $0() }
	}

}
