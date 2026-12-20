//
//  BuddyAnimatorTests.swift
//  AppTests
//
//  Frame timing on virtual time: every frame is recorded with the millisecond it
//  was shown at.
//

import XCTest
@testable import TouchbarCustomizations

final class BuddyAnimatorTests: XCTestCase {

	private struct Shown: Equatable, CustomStringConvertible {
		let ms: Int
		let mood: BuddyMood
		let frame: Int
		var description: String { "\(ms) \(mood.rawValue) \(frame)" }
	}

	private var scheduler: FakeBuddyScheduler!
	private var shown: [Shown] = []

	override func setUp() {
		super.setUp()
		scheduler = FakeBuddyScheduler()
		shown = []
	}

	private func makeAnimator(reduceMotion: Bool = false) throws -> BuddyAnimator {
		let sheet = try BuddySheet.load(from: Bundle(for: BuddyWidget.self))
		let animator = BuddyAnimator(sheet: sheet, scheduler: scheduler, reduceMotion: reduceMotion)
		animator.onFrame = { [unowned self] mood, frame in
			self.shown.append(Shown(ms: self.scheduler.nowMs, mood: mood, frame: frame))
		}
		return animator
	}

	private func s(_ ms: Int, _ mood: BuddyMood, _ frame: Int) -> Shown {
		return Shown(ms: ms, mood: mood, frame: frame)
	}

	/// Frames shown from `index` on.
	private func shown(from index: Int) -> [Shown] {
		return Array(shown[index...])
	}

	func testStartsPausedAndSchedulesNothing() throws {
		let animator = try makeAnimator()
		XCTAssertTrue(animator.isPaused)
		XCTAssertEqual(animator.base, .idle)
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertEqual(shown, [])
	}

	func testIdleLoops() throws {
		let animator = try makeAnimator()
		animator.resume()
		scheduler.advance(to: 2000)
		XCTAssertEqual(shown, [s(0, .idle, 0), s(1200, .idle, 1), s(2000, .idle, 0)])
	}

	func testBlinkEvery4To7Seconds() throws {
		scheduler.randomValue = 5000
		let animator = try makeAnimator()
		animator.resume()
		XCTAssertEqual(scheduler.randomRanges.last, 4000...7000)
		scheduler.advance(to: 4999)
		let before = shown.count
		scheduler.advance(to: 5210)
		XCTAssertEqual(shown(from: before), [s(5000, .blink, 0), s(5060, .blink, 1), s(5150, .blink, 2), s(5210, .idle, 0)])
		XCTAssertEqual(scheduler.randomRanges.count, 2, "the next blink is drawn again")
		XCTAssertEqual(animator.current?.mood, .idle)
	}

	func testTrackChangeHopsOnceThenRests() throws {
		let animator = try makeAnimator()
		animator.resume()
		animator.setBase(.music)
		let before = shown.count
		animator.trackDidChange()
		scheduler.advance(to: 10_000)
		XCTAssertEqual(shown(from: before), [s(0, .music, 0), s(120, .music, 1), s(280, .music, 2), s(400, .music, 3)])
		XCTAssertEqual(scheduler.pendingCount, 0, "the rest frame is held")
	}

	func testMusicWithoutTrackChangeShowsRestFrame() throws {
		let animator = try makeAnimator()
		animator.resume()
		animator.setBase(.music)
		XCTAssertEqual(shown.last, s(0, .music, 3))
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testZeroDurationNeverSchedules() throws {
		let animator = try makeAnimator()
		animator.resume()
		animator.setBase(.muted)
		XCTAssertEqual(shown.last, s(0, .muted, 0))
		XCTAssertEqual(scheduler.pendingCount, 0)
		animator.setBase(.music)
		XCTAssertEqual(shown.last, s(0, .music, 3))
		XCTAssertEqual(scheduler.pendingCount, 0)
		let count = shown.count
		scheduler.advance(to: 10_000)
		XCTAssertEqual(shown.count, count)
	}

	func testRepeatTrackChangeWithin1sIgnored() throws {
		let animator = try makeAnimator()
		animator.resume()
		animator.setBase(.music)
		animator.trackDidChange()
		scheduler.advance(to: 600)
		let afterFirst = shown.count
		animator.trackDidChange()
		scheduler.advance(to: 999)
		XCTAssertEqual(shown.count, afterFirst, "a second change within 1 s is ignored")
		scheduler.advance(to: 1000)
		animator.trackDidChange()
		scheduler.advance(to: 2000)
		XCTAssertEqual(shown(from: afterFirst), [s(1000, .music, 0), s(1120, .music, 1), s(1280, .music, 2), s(1400, .music, 3)])
	}

	func testHopNeverRestartsMidHop() throws {
		let animator = try makeAnimator()
		animator.resume()
		animator.setBase(.music)
		let before = shown.count
		animator.trackDidChange()
		scheduler.advance(to: 200)
		animator.trackDidChange()
		scheduler.advance(to: 5000)
		XCTAssertEqual(shown(from: before), [s(0, .music, 0), s(120, .music, 1), s(280, .music, 2), s(400, .music, 3)])
	}

	func testTrackChangeOutsideMusicDoesNothing() throws {
		let animator = try makeAnimator()
		animator.resume()
		let before = shown.count
		animator.trackDidChange()
		XCTAssertEqual(shown.count, before)
	}

	func testHappyThenIdle() throws {
		let animator = try makeAnimator()
		animator.resume()
		scheduler.advance(to: 500)
		let before = shown.count
		animator.celebrate()
		scheduler.advance(to: 1700)
		XCTAssertEqual(shown(from: before), [s(500, .happy, 0), s(620, .happy, 1), s(860, .happy, 2), s(1260, .idle, 0)])
		scheduler.advance(to: 2460)
		XCTAssertEqual(shown.last, s(2460, .idle, 1), "the idle loop starts again")
	}

	func testHappyReturnsToTheBaseThatChangedMeanwhile() throws {
		let animator = try makeAnimator()
		animator.resume()
		animator.celebrate()
		animator.setBase(.music)
		XCTAssertEqual(shown.last, s(0, .happy, 0), "the celebration finishes first")
		scheduler.advance(to: 2000)
		XCTAssertEqual(shown.last, s(760, .music, 3))
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testReduceMotionStillFrames() throws {
		let animator = try makeAnimator(reduceMotion: true)
		animator.resume()
		XCTAssertEqual(shown.last, s(0, .idle, 0))
		XCTAssertEqual(scheduler.pendingCount, 0, "no breathing, no blink")
		XCTAssertEqual(scheduler.randomRanges, [])

		animator.setBase(.music)
		XCTAssertEqual(shown.last, s(0, .music, 1))
		animator.trackDidChange()
		XCTAssertEqual(shown.last, s(0, .music, 1), "no hop")
		XCTAssertEqual(scheduler.pendingCount, 0)

		animator.setBase(.sleep)
		XCTAssertEqual(shown.last, s(0, .sleep, 0))
		XCTAssertEqual(scheduler.pendingCount, 0)

		animator.setBase(.idle)
		let before = shown.count
		animator.celebrate()
		scheduler.advance(to: 5000)
		XCTAssertEqual(shown(from: before), [s(0, .happy, 2), s(760, .idle, 0)])
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testReduceMotionChangeTakesEffectImmediately() throws {
		let animator = try makeAnimator()
		animator.resume()
		animator.setBase(.music)
		animator.trackDidChange()
		XCTAssertEqual(shown.last, s(0, .music, 0))
		animator.setReduceMotion(true)
		XCTAssertEqual(shown.last, s(0, .music, 1))
		XCTAssertEqual(scheduler.pendingCount, 0)
		animator.setReduceMotion(false)
		XCTAssertEqual(shown.last, s(0, .music, 3))

		animator.setBase(.idle)
		XCTAssertGreaterThan(scheduler.pendingCount, 0)
		animator.setReduceMotion(true)
		XCTAssertEqual(shown.last, s(0, .idle, 0))
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testAnimatorPausesWhenRowInactive() throws {
		let animator = try makeAnimator()
		animator.resume()
		XCTAssertGreaterThan(scheduler.pendingCount, 0)
		animator.pause()
		XCTAssertTrue(animator.isPaused)
		XCTAssertEqual(scheduler.pendingCount, 0)
		let count = shown.count
		animator.setBase(.muted)
		animator.celebrate()
		scheduler.advance(to: 10_000)
		XCTAssertEqual(shown.count, count, "nothing is shown while paused")
		animator.resume()
		XCTAssertEqual(shown.last, s(10_000, .muted, 0))
	}

	func testReleasedWithPendingTimers() throws {
		weak var weakAnimator: BuddyAnimator?
		try autoreleasepool {
			let animator = try makeAnimator()
			animator.resume()
			weakAnimator = animator
		}
		XCTAssertNil(weakAnimator)
		XCTAssertEqual(scheduler.pendingCount, 0, "timers are cancelled with the animator")
	}

}
