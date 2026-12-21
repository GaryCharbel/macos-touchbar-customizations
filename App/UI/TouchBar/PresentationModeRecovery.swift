//
//  PresentationModeRecovery.swift
//  TouchbarCustomizations
//
//  The system Touch Bar mode (`com.apple.touchbar.agent` PresentationModeGlobal) is changed
//  when the row is presented and put back when it is dismissed. A run that ends without the
//  dismiss (killed, crashed) leaves the app's mode behind: with Full width that is "app",
//  which hides the Control Strip. So the mode the row replaces is saved in the app's own
//  defaults until it is put back, and the next launch can tell a stale mode from the user's (#15).
//  Logic only: the writes go through `TouchBarHelper` / `PrivateAPI.presenter`.
//

import Foundation

enum PresentationModeRecovery {

	/// The mode saved before the row first changed the system mode, or `nil` when nothing is pending.
	static var savedOriginal: PresentationMode? {
		let mode: PresentationMode = Preferences[.presentationModeToRestore]
		return mode == .undefined ? nil : mode
	}

	/// The mode to put back: the user's recorded mode, else the saved original. Never `.undefined`.
	static var restoreTarget: PresentationMode? {
		let user: PresentationMode = Preferences[.userDefinedPresentationMode]
		return user == .undefined ? savedOriginal : user
	}

	/// Launch. A saved original means the last run never put the mode back (`isStale`).
	/// When the user's mode is not recorded yet, it is recorded from the saved original if there
	/// is one, otherwise from the system's current mode (a clean first launch).
	static func resolveAtLaunch(currentMode: PresentationMode) -> (target: PresentationMode, isStale: Bool) {
		let isStale = savedOriginal != nil
		if Preferences[.userDefinedPresentationMode] as PresentationMode == .undefined {
			let recorded = savedOriginal ?? (currentMode == .undefined ? .appWithControlStrip : currentMode)
			Preferences[.userDefinedPresentationMode] = recorded.rawValue
		}
		if isStale {
			Roger.debug("[PresentationModeRecovery] The last run left the Touch Bar mode as \(currentMode); restoring \(restoreTarget ?? currentMode).")
		}
		return (restoreTarget ?? currentMode, isStale)
	}

	/// Before the row writes `newMode`: saves the mode it replaces. An earlier saved mode is kept,
	/// because the current one may be a stale mode the app itself left.
	static func willChange(from currentMode: PresentationMode, to newMode: PresentationMode) {
		guard currentMode != newMode, savedOriginal == nil, currentMode != .undefined else {
			return
		}
		Preferences[.presentationModeToRestore] = currentMode.rawValue
	}

	/// Puts the user's mode back and forgets the saved one. Writes nothing when there is no target.
	static func restore() {
		if let target = restoreTarget {
			TouchBarHelper.setPresentationMode(to: target)
		}
		Preferences.store.removeObject(forKey: Preferences.Keys.presentationModeToRestore.rawValue)
	}
}

/// Turns the given signals (SIGTERM from `kill`, SIGINT, SIGHUP) into a call on the main queue,
/// so they end the app through the normal quit, which restores the Touch Bar mode. SIGKILL
/// cannot be caught; the next launch recovers from that (`PresentationModeRecovery`).
final class TerminationSignalHandler {
	private var sources: [DispatchSourceSignal] = []
	private let signals: [Int32]

	init(signals: [Int32], handler: @escaping () -> Void) {
		self.signals = signals
		for number in signals {
			// The default action would end the process before the main queue runs.
			signal(number, SIG_IGN)
			let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
			source.setEventHandler(handler: handler)
			source.resume()
			sources.append(source)
		}
	}

	/// Stops listening and gives the signals back their default action.
	func cancel() {
		sources.forEach { $0.cancel() }
		sources.removeAll()
		signals.forEach { signal($0, SIG_DFL) }
	}
}
