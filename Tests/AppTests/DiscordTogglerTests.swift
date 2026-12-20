//
//  DiscordTogglerTests.swift
//  AppTests
//
//  One tap, one AXPress on Discord's own Mute or Deafen button, and only that
//  button (spike, 2026-12-19). Fakes only: the real Discord is never pressed.
//

import XCTest
@testable import TouchbarCustomizations

final class DiscordTogglerTests: XCTestCase {

	private let pid: pid_t = 4242
	private let inCall = ["Turn On Camera", "Mute", "Deafen", "Disconnect"]

	private var reader: FakeAXReader!
	private var processes: FakeDiscordProcesses!
	private var scheduler: FakeBuddyScheduler!
	private var row: DiscordFunctionRow!
	private var clock: TimeInterval = 100

	override func setUp() {
		super.setUp()
		reader = FakeAXReader()
		processes = FakeDiscordProcesses()
		scheduler = FakeBuddyScheduler()
	}

	private static func activeActivity() -> RowActivity {
		let activity = RowActivity(notificationCenter: NotificationCenter())
		activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: true)
		return activity
	}

	private func makeToggler(labels: [String]) -> DiscordToggler {
		reader.rows[pid] = labels
		processes.pids = [pid]
		row = DiscordFunctionRow(reader: reader, workspace: processes,
								 activity: DiscordTogglerTests.activeActivity(),
								 scheduler: scheduler, readQueue: nil)
		row.isOnRow = true
		scheduler.advance(by: 0)
		return DiscordToggler(row: row, reader: reader, method: .axPress, clock: { [unowned self] in self.clock },
							  pressQueue: nil)
	}

	private func reread() {
		reader.emit(pid: pid, role: "AXButton")
		scheduler.advance(by: DiscordFunctionRow.minReadGapMs)
	}

	/// A fresh, independent set of fakes, row and toggler for one case of a test.
	private struct Fixture {
		let reader = FakeAXReader()
		let processes = FakeDiscordProcesses()
		let scheduler = FakeBuddyScheduler()
		let row: DiscordFunctionRow
		let toggler: DiscordToggler

		init(labels: [String], pid: pid_t) {
			reader.rows[pid] = labels
			processes.pids = [pid]
			row = DiscordFunctionRow(reader: reader, workspace: processes,
									 activity: DiscordTogglerTests.activeActivity(),
									 scheduler: scheduler, readQueue: nil)
			row.isOnRow = true
			scheduler.advance(by: 0)
			var clock: TimeInterval = 0
			toggler = DiscordToggler(row: row, reader: reader, method: .axPress,
									 clock: { clock += 1; return clock }, pressQueue: nil)
		}
	}

	func testPressesTheMatchingButton() {
		let toggler = makeToggler(labels: inCall)
		toggler.toggle(.mute)
		XCTAssertEqual(reader.pressed, ["Mute"])
		clock += 1
		toggler.toggle(.deafen)
		XCTAssertEqual(reader.pressed, ["Mute", "Deafen"])
	}

	func testPressesTheOnLabelsToo() {
		let toggler = makeToggler(labels: ["Unmute", "Undeafen", "Disconnect"])
		toggler.toggle(.mute)
		toggler.toggle(.deafen)
		XCTAssertEqual(reader.pressed, ["Unmute", "Undeafen"])
	}

	func testNeverPressesDisconnectOrCamera() {
		for order in permutations(inCall) {
			let fixture = Fixture(labels: order, pid: pid)
			fixture.toggler.toggle(.mute)
			fixture.toggler.toggle(.deafen)
			XCTAssertEqual(fixture.reader.pressed, ["Mute", "Deafen"], "order \(order)")
		}
		// Only Disconnect and the camera on the row: nothing to press.
		let fixture = Fixture(labels: ["Disconnect", "Turn On Camera"], pid: pid)
		fixture.toggler.toggle(.mute)
		fixture.toggler.toggle(.deafen)
		XCTAssertEqual(fixture.reader.pressAttempts, 0)
	}

	func testPressIsDebounced() {
		let toggler = makeToggler(labels: inCall)
		toggler.toggle(.mute)
		clock += 0.299
		toggler.toggle(.mute)
		XCTAssertEqual(reader.pressed, ["Mute"])
		toggler.toggle(.deafen)
		XCTAssertEqual(reader.pressed, ["Mute", "Deafen"], "each kind has its own 300 ms")
		clock += 0.001
		toggler.toggle(.mute)
		XCTAssertEqual(reader.pressed, ["Mute", "Deafen", "Mute"])
	}

	func testNothingWhenNotInCall() {
		let toggler = makeToggler(labels: ["Mute", "Deafen"])
		XCTAssertFalse(row.state.inCall)
		toggler.toggle(.mute)
		toggler.toggle(.deafen)
		XCTAssertEqual(reader.pressAttempts, 0)
	}

	func testNothingWhenDiscordIsNotRunning() {
		let toggler = makeToggler(labels: inCall)
		processes.quitAll()
		toggler.toggle(.mute)
		XCTAssertEqual(reader.pressAttempts, 0)
	}

	func testUnknownLabelsAreInert() {
		let german = makeToggler(labels: ["Disconnect", "Stummschalten", "Ton aus"])
		german.toggle(.mute)
		german.toggle(.deafen)
		XCTAssertEqual(reader.pressAttempts, 0)

		let blank = Fixture(labels: inCall, pid: pid)
		blank.reader.rows[pid] = ["", "", ""]
		blank.reader.emit(pid: pid, role: "AXButton")
		blank.scheduler.advance(by: DiscordFunctionRow.minReadGapMs)
		XCTAssertEqual(blank.row.state, .unknown)
		blank.toggler.toggle(.mute)
		XCTAssertEqual(blank.reader.pressAttempts, 0)

		// Mic readable, sound not: only the mic can be pressed.
		let half = Fixture(labels: ["Disconnect", "Mute", "Ton aus"], pid: pid)
		half.toggler.toggle(.deafen)
		XCTAssertEqual(half.reader.pressAttempts, 0)
		half.toggler.toggle(.mute)
		XCTAssertEqual(half.reader.pressed, ["Mute"])
	}

	func testLabelChangedRightBeforePressSendsNothing() {
		let toggler = makeToggler(labels: inCall)
		reader.labelsChangingBeforePress = ["Mute"]
		toggler.toggle(.mute)
		XCTAssertEqual(reader.pressAttempts, 1)
		XCTAssertTrue(reader.pressed.isEmpty)
	}

	func testGlyphWaitsForConfirmation() {
		let toggler = makeToggler(labels: inCall)
		let before = row.state
		var changes = 0
		row.onChange = { _ in changes += 1 }
		toggler.toggle(.mute)
		XCTAssertEqual(row.state, before, "the toggler never sets the state")
		XCTAssertEqual(changes, 0)

		reader.rows[pid] = ["Turn On Camera", "Unmute", "Deafen", "Disconnect"]
		reread()
		XCTAssertEqual(row.state.mic, .muted)
		XCTAssertEqual(changes, 1)
	}

	func testOneTapIsOnePressAndNoRestore() {
		let toggler = makeToggler(labels: inCall)
		toggler.toggle(.mute)
		reader.rows[pid] = ["Turn On Camera", "Unmute", "Deafen", "Disconnect"]
		reread()
		clock += 5
		scheduler.advance(by: 10_000)
		XCTAssertEqual(reader.pressed, ["Mute"])
	}

	/// After Discord restarts under a new pid, the old process's buttons are gone: nothing
	/// is pressed until a read of the new process lands.
	func testTogglerRefusesAfterPidChangeUntilARead() {
		let toggler = makeToggler(labels: inCall)
		reader.rows[7] = inCall
		processes.replace(with: [7])
		toggler.toggle(.mute)
		XCTAssertEqual(reader.pressAttempts, 0)
		scheduler.advance(by: DiscordFunctionRow.minReadGapMs)
		toggler.toggle(.mute)
		XCTAssertEqual(reader.pressed, ["Mute"])
	}

	func testPressRunsOnTheQueueGiven() {
		reader.rows[pid] = inCall
		processes.pids = [pid]
		row = DiscordFunctionRow(reader: reader, workspace: processes,
								 activity: DiscordTogglerTests.activeActivity(),
								 scheduler: scheduler, readQueue: nil)
		row.isOnRow = true
		scheduler.advance(by: 0)
		let queue = DispatchQueue(label: "test.discord-press")
		let toggler = DiscordToggler(row: row, reader: reader, method: .axPress, clock: { 1 }, pressQueue: queue)
		toggler.toggle(.mute)
		queue.sync {}
		XCTAssertEqual(reader.pressed, ["Mute"])
	}

	private func permutations(_ items: [String]) -> [[String]] {
		guard items.count > 1 else {
			return [items]
		}
		return items.indices.flatMap { i -> [[String]] in
			var rest = items
			let first = rest.remove(at: i)
			return permutations(rest).map { [first] + $0 }
		}
	}

}
