//
//  BuddyInputs.swift
//  Touchbar Customizations
//
//  What the buddy reacts to (away, muted, playing), the mood they give, and the
//  away source. The Now Playing notifications are declared here; the Now Playing
//  widget posts them.
//

import Combine
import CoreGraphics
import Foundation

extension Notification.Name {
	/// Posted when the playing track changes. The buddy hops once, but only while music is
	/// its mood: post `.nowPlayingStateDidChange` (isPlaying) before the track change.
	static let nowPlayingTrackDidChange = Notification.Name("com.garycharbel.touchbar-customizations.nowPlayingTrackDidChange")
	/// Posted when playback starts or stops, with `userInfo["isPlaying"]: Bool`. Post the
	/// state before `.nowPlayingTrackDidChange`.
	static let nowPlayingStateDidChange = Notification.Name("com.garycharbel.touchbar-customizations.nowPlayingStateDidChange")
}

struct BuddyInputs: Equatable {
	var isAway: Bool
	var isMuted: Bool
	var isPlaying: Bool
}

enum BuddyMoodResolver {

	/// Away beats muted, muted beats playing.
	static func baseMood(_ inputs: BuddyInputs) -> BuddyMood {
		if inputs.isAway {
			return .sleep
		}
		if inputs.isMuted {
			return .muted
		}
		if inputs.isPlaying {
			return .music
		}
		return .idle
	}

}

/// Something that reports whether the user is away. Runs only between `start()` and `stop()`.
protocol BuddyAwaySensing: AnyObject {
	var isAway: Bool { get }
	var onChange: ((Bool) -> Void)? { get set }
	func start()
	func stop()
}

/// Away = no keyboard or mouse input for 5 minutes. Polled every 30 s while started.
/// Public API with no permission prompt.
final class BuddyAwaySource: BuddyAwaySensing {

	static let awayAfter: TimeInterval = 300
	static let pollMs = 30_000

	/// Seconds since the last keyboard or mouse event in this login session.
	/// `kCGAnyInputEventType` (~0): this is the value that matches the HID idle time.
	static func secondsSinceLastInput() -> TimeInterval {
		guard let anyInput = CGEventType(rawValue: ~0) else {
			return 0
		}
		return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
	}

	/// The app's away source; inert under XCTest.
	static func makeDefault(scheduler: BuddyScheduling) -> BuddyAwaySource {
		return BuddyAwaySource(scheduler: scheduler,
							   idleSeconds: AppDelegate.isRunningTests ? nil : { BuddyAwaySource.secondsSinceLastInput() })
	}

	private(set) var isAway = false
	var onChange: ((Bool) -> Void)?

	/// Without an idle reader the source never polls and is never away.
	var isInert: Bool { idleSeconds == nil }

	private let scheduler: BuddyScheduling
	private let idleSeconds: (() -> TimeInterval)?
	private var poll: Cancellable?

	init(scheduler: BuddyScheduling, idleSeconds: (() -> TimeInterval)?) {
		self.scheduler = scheduler
		self.idleSeconds = idleSeconds
	}

	deinit {
		poll?.cancel()
	}

	func start() {
		guard idleSeconds != nil, poll == nil else {
			return
		}
		check()
	}

	func stop() {
		poll?.cancel()
		poll = nil
	}

	private func check() {
		guard let idleSeconds else {
			return
		}
		let away = idleSeconds() >= BuddyAwaySource.awayAfter
		poll = scheduler.after(BuddyAwaySource.pollMs) { [weak self] in
			self?.check()
		}
		if away != isAway {
			isAway = away
			onChange?(away)
		}
	}

}
