//
//  BuddyAnimator.swift
//  Touchbar Customizations
//
//  Decides which frame of the sheet is on screen. One frame timer at a time
//  (plus the next blink while idle); a frame lasting 0 ms is held and never
//  scheduled. Under Reduce Motion every mood is one still frame.
//

import Combine
import Foundation

/// Time for the buddy. The app uses run-loop timers; tests use virtual time.
protocol BuddyScheduling {
	/// Runs `block` once on the main thread after `ms` milliseconds, unless cancelled.
	func after(_ ms: Int, _ block: @escaping () -> Void) -> Cancellable
	/// Seconds on a monotonic clock.
	func now() -> TimeInterval
	func random(in range: ClosedRange<Int>) -> Int
}

/// One-shot `Timer`s on the main run loop in `.common` mode (they keep running while a
/// menu-bar menu is open). Cancelling, or dropping the returned token, invalidates the timer.
final class TimerBuddyScheduler: BuddyScheduling {

	/// The app's scheduler; under XCTest an inert one, so nothing ticks on real time.
	static func makeDefault() -> BuddyScheduling {
		return AppDelegate.isRunningTests ? InertBuddyScheduler() : TimerBuddyScheduler()
	}

	func after(_ ms: Int, _ block: @escaping () -> Void) -> Cancellable {
		let timer = Timer(timeInterval: TimeInterval(ms) / 1000, repeats: false) { _ in
			block()
		}
		// A little slack lets macOS coalesce wake-ups; frames are 60 ms or longer.
		timer.tolerance = min(TimeInterval(ms) / 1000 * 0.1, 0.05)
		RunLoop.main.add(timer, forMode: .common)
		return AnyCancellable { timer.invalidate() }
	}

	func now() -> TimeInterval {
		return ProcessInfo.processInfo.systemUptime
	}

	func random(in range: ClosedRange<Int>) -> Int {
		return Int.random(in: range)
	}

}

/// Never runs anything.
final class InertBuddyScheduler: BuddyScheduling {

	func after(_ ms: Int, _ block: @escaping () -> Void) -> Cancellable {
		return AnyCancellable {}
	}

	func now() -> TimeInterval {
		return 0
	}

	func random(in range: ClosedRange<Int>) -> Int {
		return range.lowerBound
	}

}

final class BuddyAnimator {

	/// The next blink, while idle.
	static let blinkIntervalMs = 4000...7000
	/// Track changes closer together than this play one hop.
	static let trackChangeDebounce: TimeInterval = 1

	/// Called with each frame to show (also when the same frame is shown again).
	var onFrame: ((BuddyMood, Int) -> Void)?

	private(set) var base: BuddyMood = .idle
	private(set) var reduceMotion: Bool
	/// Starts paused: nothing is shown or scheduled until `resume()`.
	private(set) var isPaused = true
	private(set) var current: (mood: BuddyMood, frame: Int)?

	private enum Overlay {
		case none, blink, hop, happy
	}

	private let moods: [BuddyMood: BuddySheet.Mood]
	private let scheduler: BuddyScheduling
	private var overlay = Overlay.none
	private var frameTimer: Cancellable?
	private var blinkTimer: Cancellable?
	private var lastHop: TimeInterval?

	init(sheet: BuddySheet, scheduler: BuddyScheduling, reduceMotion: Bool) {
		var moods: [BuddyMood: BuddySheet.Mood] = [:]
		for mood in BuddyMood.allCases {
			moods[mood] = sheet.mood(mood)
		}
		self.moods = moods
		self.scheduler = scheduler
		self.reduceMotion = reduceMotion
	}

	deinit {
		cancelTimers()
	}

	// MARK: Inputs

	/// The mood the inputs call for. Blink is not a base mood; happy is `celebrate()`.
	func setBase(_ mood: BuddyMood) {
		switch mood {
		case .happy:
			celebrate()
			return
		case .blink:
			setBase(.idle)
			return
		default:
			break
		}
		guard mood != base else {
			return
		}
		base = mood
		// A celebration finishes first, then shows the new base.
		guard !isPaused, overlay != .happy else {
			return
		}
		showBase()
	}

	/// One hop on music, then the rest frame. Ignored mid-hop and within 1 s of the last hop.
	func trackDidChange() {
		guard !isPaused, !reduceMotion, base == .music, overlay == .none else {
			return
		}
		let now = scheduler.now()
		if let lastHop, now - lastHop < BuddyAnimator.trackChangeDebounce {
			return
		}
		lastHop = now
		cancelTimers()
		overlay = .hop
		play(.music, frame: 0, then: nil)
	}

	/// One happy hop (an app opened from the Launcher), then back to the base mood.
	func celebrate() {
		guard !isPaused, overlay != .happy else {
			return
		}
		cancelTimers()
		overlay = .happy
		let finish: () -> Void = { [weak self] in
			self?.overlay = .none
			self?.showBase()
		}
		if reduceMotion {
			showStill(.happy)
			let total = moods[.happy]?.frames.reduce(0) { $0 + $1.durationMs } ?? 0
			frameTimer = scheduler.after(total, finish)
		} else {
			play(.happy, frame: 0, then: finish)
		}
	}

	func setReduceMotion(_ on: Bool) {
		guard on != reduceMotion else {
			return
		}
		reduceMotion = on
		if !isPaused {
			showBase()
		}
	}

	/// Stops every timer; nothing is shown until `resume()`.
	func pause() {
		isPaused = true
		overlay = .none
		cancelTimers()
	}

	/// Shows the base mood's frame at once and starts its animation.
	func resume() {
		guard isPaused else {
			return
		}
		isPaused = false
		showBase()
	}

	// MARK: Playing

	private func showBase() {
		cancelTimers()
		overlay = .none
		if reduceMotion {
			showStill(base)
			return
		}
		if base == .music {
			// No track change seen yet: rest, don't hop.
			let rest = moods[.music]?.restFrame ?? 0
			show(.music, rest)
			return
		}
		play(base, frame: 0, then: nil)
		if base == .idle {
			scheduleBlink()
		}
	}

	private func showStill(_ mood: BuddyMood) {
		guard let still = moods[mood]?.reduceMotion else {
			show(mood, 0)
			return
		}
		show(BuddyMood(rawValue: still.mood) ?? mood, still.frame)
	}

	/// Shows `frame` and schedules the next one; a 0 ms frame is held. At the end a
	/// looping mood starts again, a one-shot calls `completion`.
	private func play(_ mood: BuddyMood, frame: Int, then completion: (() -> Void)?) {
		guard let spec = moods[mood], spec.frames.indices.contains(frame) else {
			completion?()
			return
		}
		show(mood, frame)
		let duration = spec.frames[frame].durationMs
		guard duration > 0 else {
			if overlay == .hop {
				overlay = .none
			}
			return
		}
		frameTimer = scheduler.after(duration) { [weak self] in
			guard let self else {
				return
			}
			let next = frame + 1
			if next < spec.frames.count {
				self.play(mood, frame: next, then: completion)
			} else if spec.loop {
				self.play(mood, frame: 0, then: completion)
			} else {
				completion?()
			}
		}
	}

	private func scheduleBlink() {
		let delay = scheduler.random(in: BuddyAnimator.blinkIntervalMs)
		blinkTimer = scheduler.after(delay) { [weak self] in
			guard let self, self.base == .idle, self.overlay == .none, !self.reduceMotion else {
				return
			}
			self.frameTimer?.cancel()
			self.overlay = .blink
			self.play(.blink, frame: 0) { [weak self] in
				self?.showBase()
			}
		}
	}

	private func show(_ mood: BuddyMood, _ frame: Int) {
		current = (mood, frame)
		onFrame?(mood, frame)
	}

	private func cancelTimers() {
		frameTimer?.cancel()
		frameTimer = nil
		blinkTimer?.cancel()
		blinkTimer = nil
	}

}
