//
//  DiscordVoiceStatus.swift
//  Touchbar Customizations
//
//  What the voice status shows: the voice channel's name, or the name of whoever is
//  speaking, from the local RPC session's events. A name stays 1 s after its speaker
//  stops, so the text does not flicker, and redraws are coalesced to at most 10 a
//  second. Channel and member names are held in memory only while shown; nothing is
//  written or logged. Main thread only.
//

import Combine
import Foundation

extension NSNotification.Name {
	/// Manage widgets… › Discord › "Show voice channel" changed.
	static let discordVoiceStatusDidChange = NSNotification.Name("discordVoiceStatusDidChange")
	/// The voice-status session's state changed (object: the session).
	static let discordVoiceSessionDidChange = NSNotification.Name("discordVoiceSessionDidChange")
}

final class DiscordVoiceStatus {

	/// The channel's name while the user is in a voice channel.
	private(set) var channel: String?
	/// The name shown for the current (or, for 1 s, the last) speaker.
	private(set) var speaker: String?
	/// Someone known is speaking now: the red dot shows.
	private(set) var isSpeaking = false
	/// Called on main after the shown state changed, at most `maxHz` times a second.
	var onChange: (() -> Void)?

	private let scheduler: BuddyScheduling
	private let minIntervalMs: Int
	private let holdMs: Int

	private var members: [String: String] = [:]
	/// User ids speaking now, oldest first.
	private var speaking: [String] = []
	/// The last speaker's name while it is held after they stopped.
	private var heldName: String?
	private var hold: Cancellable?
	private var pendingRedraw: Cancellable?
	private var lastRedraw: TimeInterval?

	init(scheduler: BuddyScheduling, maxHz: Int = 10, holdMs: Int = 1000) {
		self.scheduler = scheduler
		self.minIntervalMs = 1000 / max(1, maxHz)
		self.holdMs = holdMs
	}

	deinit {
		hold?.cancel()
		pendingRedraw?.cancel()
	}

	/// "<channel>" or "<channel>, <name> speaking"; nil out of a channel.
	var accessibilityValue: String? {
		guard let channel else {
			return nil
		}
		guard let speaker, isSpeaking else {
			return channel
		}
		return "\(channel), \(speaker) speaking"
	}

	func handle(_ event: DiscordRPCEvent) {
		switch event {
		case let .channel(_, name, members):
			channel = name
			self.members = members
			speaking.removeAll()
			endHold()
		case .noChannel:
			return clear()
		case let .speakingStarted(user):
			speaking.removeAll { $0 == user }
			speaking.append(user)
		case let .speakingStopped(user):
			speaking.removeAll { $0 == user }
		case let .memberUpdated(user, name):
			members[user] = name
		case let .memberLeft(user):
			members[user] = nil
			speaking.removeAll { $0 == user }
		}
		update()
	}

	/// Forgets every name (out of a channel, signed out, the switch off).
	func clear() {
		channel = nil
		members.removeAll()
		speaking.removeAll()
		endHold()
		update()
	}

	// MARK: Speaker and hold

	private func update() {
		let current = speaking.reversed().compactMap { members[$0] }.first { !$0.isEmpty }
		if let current {
			endHold()
			speaker = current
			isSpeaking = true
		} else if isSpeaking, let shown = speaker {
			// The speaker stopped: keep their name for `holdMs`.
			isSpeaking = false
			heldName = shown
			hold = scheduler.after(holdMs) { [weak self] in
				guard let self else {
					return
				}
				self.hold = nil
				self.heldName = nil
				self.speaker = nil
				self.redraw()
			}
		} else if heldName == nil {
			speaker = nil
			isSpeaking = false
		}
		redraw()
	}

	private func endHold() {
		hold?.cancel()
		hold = nil
		heldName = nil
		if speaking.isEmpty {
			speaker = nil
			isSpeaking = false
		}
	}

	// MARK: Coalescing

	/// Draws now if the last redraw was at least `minIntervalMs` ago, else once at the end
	/// of that interval.
	private func redraw() {
		guard pendingRedraw == nil else {
			return
		}
		let now = scheduler.now()
		let elapsedMs = lastRedraw.map { Int(((now - $0) * 1000).rounded()) } ?? Int.max
		if elapsedMs >= minIntervalMs {
			lastRedraw = now
			onChange?()
			return
		}
		pendingRedraw = scheduler.after(minIntervalMs - elapsedMs) { [weak self] in
			guard let self else {
				return
			}
			self.pendingRedraw = nil
			self.lastRedraw = self.scheduler.now()
			self.onChange?()
		}
	}

}
