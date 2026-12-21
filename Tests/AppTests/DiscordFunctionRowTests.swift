//
//  DiscordFunctionRowTests.swift
//  AppTests
//
//  Reading Discord's mute and deafen buttons: event-driven, a 5 s fallback only
//  while the row is active, nothing without Accessibility. Fakes only.
//

import ApplicationServices
import XCTest
@testable import TouchbarCustomizations

final class DiscordFunctionRowTests: XCTestCase {

	private let pid: pid_t = 4242
	private let inCallMuteOn = ["Turn On Camera", "Mute", "Deafen", "Disconnect"]
	private let inCallMuted = ["Turn On Camera", "Unmute", "Deafen", "Disconnect"]

	private var reader: FakeAXReader!
	private var processes: FakeDiscordProcesses!
	private var activity: RowActivity!
	private var scheduler: FakeBuddyScheduler!

	override func setUp() {
		super.setUp()
		current = nil
		reader = FakeAXReader()
		processes = FakeDiscordProcesses()
		activity = RowActivity(notificationCenter: NotificationCenter())
		scheduler = FakeBuddyScheduler()
	}

	/// Keeps the row under test alive even when a test only discards it with `_ =`.
	private var current: DiscordFunctionRow?

	private func makeRow(onRow: Bool = true) -> DiscordFunctionRow {
		let row = DiscordFunctionRow(reader: reader, workspace: processes, activity: activity,
									 scheduler: scheduler, readQueue: nil)
		row.isOnRow = onRow
		current = row
		return row
	}

	private func setActive(_ active: Bool) {
		activity.update(rowVisible: active, locked: false, screensAsleep: false, touchBarAvailable: true)
	}

	/// Discord running and in a call, its first read done.
	private func makeRunningRow(labels: [String], active: Bool = true) -> DiscordFunctionRow {
		setActive(active)
		reader.rows[pid] = labels
		processes.pids = [pid]
		let row = makeRow()
		scheduler.advance(by: 0)
		return row
	}

	/// Lets any pending event-driven read run (reads keep a minimum gap).
	private func settle() {
		scheduler.advance(by: DiscordFunctionRow.minReadGapMs)
	}

	func testOffRowRowNeverObservesOrPolls() {
		reader.rows[pid] = inCallMuteOn
		processes.pids = [pid]
		let row = makeRow(onRow: false)
		setActive(true)
		scheduler.advance(by: 20_000)
		XCTAssertEqual(row.observerCount, 0)
		XCTAssertFalse(row.isPolling)
		XCTAssertEqual(reader.readCount, 0)
		XCTAssertEqual(reader.activeObserverCount, 0)
	}

	func testLeavingTheRowStopsObservingAndComingBackResumes() {
		let row = makeRunningRow(labels: inCallMuteOn)
		setActive(true)
		XCTAssertEqual(row.observerCount, 1)
		XCTAssertTrue(row.isPolling)

		row.isOnRow = false
		XCTAssertEqual(row.observerCount, 0)
		XCTAssertEqual(reader.activeObserverCount, 0)
		XCTAssertFalse(row.isPolling)
		XCTAssertEqual(row.state, .notInCall)
		let reads = reader.readCount
		scheduler.advance(by: 20_000)
		XCTAssertEqual(reader.readCount, reads)

		row.isOnRow = true
		scheduler.advance(by: 0)
		XCTAssertEqual(row.observerCount, 1)
		XCTAssertTrue(row.isPolling)
		XCTAssertEqual(row.state, DiscordVoiceState(inCall: true, mic: .live, sound: .on))
	}

	func testObserverEventsAreNotReadWhileRowInactive() {
		let row = makeRunningRow(labels: inCallMuteOn, active: false)
		XCTAssertEqual(row.observerCount, 1)
		let reads = reader.readCount
		reader.rows[pid] = inCallMuted
		reader.emit(pid: pid, role: "AXButton")
		processes.emitActivation()
		settle()
		scheduler.advance(by: 2_000)
		XCTAssertEqual(reader.readCount, reads, "no read while the row is inactive")

		setActive(true)
		settle()
		XCTAssertEqual(reader.readCount, reads + 1, "one read when the row turns active again")
		XCTAssertEqual(row.state.mic, .muted)
	}

	/// Discord launching or `isOnRow` turning true while the row is inactive reads nothing;
	/// becoming active does exactly one read.
	func testLaunchOrOnRowChangeWhileInactiveReadsNothing() {
		setActive(false)
		reader.rows[pid] = inCallMuteOn
		let row = makeRow(onRow: false)
		processes.launch(pid)
		settle()
		XCTAssertEqual(reader.readCount, 0, "off the row: nothing")
		row.isOnRow = true
		settle()
		scheduler.advance(by: 2_000)
		XCTAssertEqual(reader.readCount, 0, "on the row but inactive: nothing")

		setActive(true)
		settle()
		XCTAssertEqual(reader.readCount, 1, "activation does one read")
		XCTAssertEqual(row.state.mic, .live)
	}

	/// A read already scheduled when the row goes inactive is cancelled.
	func testGoingInactiveCancelsAPendingRead() {
		_ = makeRunningRow(labels: inCallMuteOn)
		let reads = reader.readCount
		reader.emit(pid: pid, role: "AXButton")
		setActive(false)
		settle()
		scheduler.advance(by: 2_000)
		XCTAssertEqual(reader.readCount, reads, "the pending read did not run")

		setActive(true)
		settle()
		XCTAssertEqual(reader.readCount, reads + 1, "activation does one read")
	}

	func testLaunchOrQuitTellsTheOwner() {
		let row = makeRunningRow(labels: inCallMuteOn)
		var told = 0
		row.onProcessesChanged = { told += 1 }
		processes.quitAll()
		XCTAssertEqual(told, 1)
		XCTAssertEqual(row.observerCount, 0)
	}

	func testFirstReadAfterStart() {
		let row = makeRunningRow(labels: inCallMuteOn)
		XCTAssertEqual(row.state, DiscordVoiceState(inCall: true, mic: .live, sound: .on))
		XCTAssertEqual(reader.activeObserverCount, 1)
	}

	func testObserverChangeTriggersReread() {
		let row = makeRunningRow(labels: inCallMuteOn)
		var seen: [DiscordVoiceState] = []
		row.onChange = { seen.append($0) }
		let readsBefore = reader.readCount

		reader.rows[pid] = inCallMuted
		reader.emit(pid: pid, role: "AXButton")
		reader.emit(pid: pid, role: "AXCheckBox")
		XCTAssertEqual(reader.readCount, readsBefore, "the read waits for the gap")
		settle()

		XCTAssertEqual(reader.readCount, readsBefore + 1, "two notifications in one turn coalesce into one read")
		XCTAssertEqual(row.state.mic, .muted)
		XCTAssertEqual(seen, [DiscordVoiceState(inCall: true, mic: .muted, sound: .on)])
	}

	func testStaticTextNoiseIsIgnored() {
		_ = makeRunningRow(labels: inCallMuteOn)
		let readsBefore = reader.readCount
		reader.emit(pid: pid, role: "AXStaticText")
		reader.emit(pid: pid, role: nil)
		settle()
		XCTAssertEqual(reader.readCount, readsBefore)
		XCTAssertTrue(LiveAXReader.forwardsNotification(kAXTitleChangedNotification, role: "AXButton"))
		XCTAssertTrue(LiveAXReader.forwardsNotification(kAXValueChangedNotification, role: "AXCheckBox"))
		XCTAssertFalse(LiveAXReader.forwardsNotification(kAXValueChangedNotification, role: "AXStaticText"))
		XCTAssertFalse(LiveAXReader.forwardsNotification(kAXValueChangedNotification, role: nil))
	}

	func testFallbackPollOnlyWhileRowActive() {
		let row = makeRunningRow(labels: inCallMuteOn, active: false)
		var reads = reader.readCount
		scheduler.advance(by: 15_000)
		XCTAssertEqual(reader.readCount, reads, "no polling while the row is inactive")

		setActive(true)
		settle()
		reads = reader.readCount
		reader.rows[pid] = inCallMuted
		scheduler.advance(by: 5_000)
		XCTAssertEqual(reader.readCount, reads + 1)
		XCTAssertEqual(row.state.mic, .muted)
		scheduler.advance(by: 5_000)
		XCTAssertEqual(reader.readCount, reads + 2)

		setActive(false)
		reads = reader.readCount
		scheduler.advance(by: 15_000)
		XCTAssertEqual(reader.readCount, reads)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testNoPollWhileDiscordIsNotRunning() {
		let row = makeRow()
		setActive(true)
		scheduler.advance(by: 15_000)
		XCTAssertEqual(reader.readCount, 0)
		XCTAssertEqual(reader.observeCount, 0)
		XCTAssertEqual(row.state, .notInCall)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testStartsWhenDiscordLaunches() {
		setActive(true)
		let row = makeRow()
		reader.rows[pid] = inCallMuteOn
		processes.launch(pid)
		settle()
		XCTAssertEqual(reader.activeObserverCount, 1)
		XCTAssertEqual(row.state.mic, .live)
	}

	func testObserverRemovedWhenDiscordQuits() {
		let row = makeRunningRow(labels: inCallMuteOn)
		setActive(true)
		var seen: [DiscordVoiceState] = []
		row.onChange = { seen.append($0) }

		processes.quitAll()

		XCTAssertEqual(reader.activeObserverCount, 0)
		XCTAssertEqual(row.state, .notInCall)
		XCTAssertEqual(seen, [.notInCall])
		XCTAssertNil(row.button(.mute))
		let reads = reader.readCount
		scheduler.advance(by: 15_000)
		XCTAssertEqual(reader.readCount, reads)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testNoAccessibilityReadsNothing() {
		reader.trusted = false
		reader.rows[pid] = inCallMuteOn
		processes.pids = [pid]
		let row = makeRow()
		setActive(true)
		scheduler.advance(by: 15_000)
		XCTAssertEqual(reader.readCount, 0)
		XCTAssertEqual(reader.observeCount, 0)
		XCTAssertEqual(row.state, .notInCall)
		XCTAssertNil(row.button(.mute))
		XCTAssertTrue(reader.pressed.isEmpty)
	}

	func testAccessibilityGrantedLaterStartsReading() {
		reader.trusted = false
		reader.rows[pid] = inCallMuteOn
		processes.pids = [pid]
		let row = makeRow()
		setActive(true)
		scheduler.advance(by: 5_000)
		XCTAssertEqual(reader.readCount, 0)

		reader.trusted = true
		scheduler.advance(by: 5_000)
		settle()
		XCTAssertEqual(reader.activeObserverCount, 1)
		XCTAssertEqual(row.state.mic, .live)
	}

	func testButtonLookupMatchesExactDescriptionOnly() {
		let row = makeRunningRow(labels: inCallMuteOn)
		XCTAssertEqual(row.button(.mute)?.description, "Mute")
		XCTAssertEqual(row.button(.deafen)?.description, "Deafen")

		reader.rows[pid] = ["Turn On Camera", "Disconnect", "mute", "Deafen "]
		reader.emit(pid: pid, role: "AXButton")
		settle()
		XCTAssertNil(row.button(.mute))
		XCTAssertNil(row.button(.deafen))

		reader.rows[pid] = ["Turn On Camera", "Disconnect"]
		reader.emit(pid: pid, role: "AXButton")
		settle()
		for kind in [DiscordButtonKind.mute, .deafen] {
			let found = row.button(kind)?.description
			XCTAssertNotEqual(found, "Disconnect")
			XCTAssertNotEqual(found, "Turn On Camera")
			XCTAssertNil(found)
		}

		reader.rows[pid] = ["Mute", "Unmute", "Deafen", "Disconnect"]
		reader.emit(pid: pid, role: "AXButton")
		settle()
		XCTAssertNil(row.button(.mute), "two candidates: press nothing")
	}

	/// The spike saw Discord's row read blank while Discord came to the front.
	func testBlankRowIsUnknown() {
		let row = makeRunningRow(labels: inCallMuteOn)
		reader.rows[pid] = ["", "", ""]
		reader.emit(pid: pid, role: "AXButton")
		settle()
		XCTAssertEqual(row.state, .unknown)
		XCTAssertNil(row.button(.mute))
	}

	/// A row that vanishes mid-call is unknown at first; only a second empty read a
	/// second later means the call ended.
	func testRowMissingAfterCallIsUnknownUntilConfirmed() {
		let row = makeRunningRow(labels: inCallMuteOn)
		reader.rows[pid] = []
		reader.emit(pid: pid, role: "AXButton")
		settle()
		XCTAssertEqual(row.state, .unknown)

		scheduler.advance(by: DiscordFunctionRow.missingRowGraceMs - 1)
		XCTAssertEqual(row.state, .unknown)
		scheduler.advance(by: 1)
		XCTAssertEqual(row.state, .notInCall)
	}

	/// The grace running out while the row is inactive reads nothing; the activation read
	/// then settles to not-in-call.
	func testGraceElapsingWhileInactiveReadsNothing() {
		let row = makeRunningRow(labels: inCallMuteOn)
		reader.rows[pid] = []
		reader.emit(pid: pid, role: "AXButton")
		settle()
		XCTAssertEqual(row.state, .unknown)
		setActive(false)
		let reads = reader.readCount
		scheduler.advance(by: DiscordFunctionRow.missingRowGraceMs)
		XCTAssertEqual(reader.readCount, reads, "no grace re-read while inactive")

		setActive(true)
		settle()
		XCTAssertEqual(reader.readCount, reads + 1, "activation does one read")
		XCTAssertEqual(row.state, .notInCall)
	}

	func testRowReturningDuringGraceKeepsTheCall() {
		let row = makeRunningRow(labels: inCallMuteOn)
		reader.rows[pid] = []
		reader.emit(pid: pid, role: "AXButton")
		settle()
		reader.rows[pid] = inCallMuted
		reader.emit(pid: pid, role: "AXButton")
		settle()
		XCTAssertEqual(row.state, DiscordVoiceState(inCall: true, mic: .muted, sound: .on))
		scheduler.advance(by: DiscordFunctionRow.missingRowGraceMs)
		XCTAssertEqual(row.state.mic, .muted)
	}

	/// A call row without Disconnect (Discord refilling it) is not a hang-up yet: it
	/// goes through the same grace as a missing row.
	func testPartialRowWithoutDisconnectGoesThroughGrace() {
		let row = makeRunningRow(labels: inCallMuteOn)
		reader.rows[pid] = ["", "Mute", ""]
		reader.emit(pid: pid, role: "AXButton")
		settle()
		XCTAssertEqual(row.state, .unknown)

		scheduler.advance(by: DiscordFunctionRow.missingRowGraceMs - 1)
		XCTAssertEqual(row.state, .unknown)
		scheduler.advance(by: 1)
		XCTAssertEqual(row.state, .notInCall)
	}

	/// Discord leaving or taking the front re-reads at once, without waiting for the poll.
	func testActivationChangeReReads() {
		let row = makeRunningRow(labels: inCallMuteOn)
		reader.rows[pid] = ["", "", ""]
		reader.emit(pid: pid, role: "AXButton")
		settle()
		XCTAssertEqual(row.state, .unknown)

		reader.rows[pid] = inCallMuted
		processes.emitActivation()
		scheduler.advance(by: 0)
		XCTAssertEqual(row.state, DiscordVoiceState(inCall: true, mic: .muted, sound: .on))
	}

	func testActivationWithoutDiscordReadsNothing() {
		_ = makeRow()
		let before = reader.readCount
		processes.emitActivation()
		scheduler.advance(by: 0)
		XCTAssertEqual(reader.readCount, before)
	}

	/// Discord already in front when observing starts: the first switch away re-reads.
	/// A private centre and an injected front app; nothing real is asked.
	func testFirstSwitchAwayFromDiscordIsNoticed() {
		let center = NotificationCenter()
		let finder = WorkspaceDiscordProcesses(notificationCenter: center,
											   frontmostBundleIdentifier: { WorkspaceDiscordProcesses.bundleIdentifier })
		var calls = 0
		let token = finder.observeActivation { calls += 1 }
		let other = [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current]
		center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil, userInfo: other)
		XCTAssertEqual(calls, 1)
		center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil, userInfo: other)
		XCTAssertEqual(calls, 1, "a switch between two other apps reads nothing")
		token.cancel()
	}

	func testNotInCallStaysNotInCallWithoutGrace() {
		let row = makeRunningRow(labels: [], active: false)
		XCTAssertEqual(row.state, .notInCall)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	/// Discord can run as two processes; the one with a readable row wins.
	func testReadsTheProcessThatHasTheRow() {
		setActive(true)
		reader.rows[1] = []
		reader.rows[2] = inCallMuted
		processes.pids = [1, 2]
		let row = makeRow()
		settle()
		XCTAssertEqual(row.state.mic, .muted)
		XCTAssertEqual(reader.activeObserverCount, 2)
	}

	func testBlankRowWhileNotInCallStaysNotInCall() {
		let row = makeRunningRow(labels: ["", "", ""], active: false)
		XCTAssertEqual(row.state, .notInCall)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	/// The element is gone, so its role can't be read: a destroyed button (a call ending)
	/// still triggers one coalesced re-read, and the 1 s grace still applies.
	func testDestroyedNotificationTriggersReread() {
		let row = makeRunningRow(labels: inCallMuteOn)
		XCTAssertTrue(LiveAXReader.forwardsNotification(kAXUIElementDestroyedNotification, role: nil))
		let reads = reader.readCount
		reader.rows[pid] = []
		reader.emit(pid: pid, notification: kAXUIElementDestroyedNotification, role: nil)
		reader.emit(pid: pid, notification: kAXUIElementDestroyedNotification, role: nil)
		settle()
		XCTAssertEqual(reader.readCount, reads + 1)
		XCTAssertEqual(row.state, .unknown)
		scheduler.advance(by: DiscordFunctionRow.missingRowGraceMs)
		XCTAssertEqual(row.state, .notInCall)
	}

	/// No polling while the observer works. A notification in the last 5 s
	/// skips the fallback read; a quiet observer gets polled again.
	func testNoFallbackReadWhileTheObserverIsBusy() {
		_ = makeRunningRow(labels: inCallMuteOn)
		setActive(true)
		settle()
		scheduler.advance(by: 4_000)
		reader.emit(pid: pid, role: "AXButton")
		settle()
		let reads = reader.readCount
		scheduler.advance(by: 1_000)
		XCTAssertEqual(reader.readCount, reads, "a notification 1 s ago: no fallback read")
		scheduler.advance(by: 5_000)
		XCTAssertEqual(reader.readCount, reads + 1, "quiet for 6 s: the fallback reads again")
	}

	func testPollKeepsTryingWhenTheObserverCannotAttach() {
		reader.rows[pid] = inCallMuteOn
		processes.pids = [pid]
		reader.observeFails = true
		let row = makeRow()
		setActive(true)
		settle()
		let attempts = reader.observeCount
		scheduler.advance(by: 5_000)
		XCTAssertEqual(reader.observeCount, attempts + 1)
		settle()
		XCTAssertEqual(row.state.mic, .live, "with no observer, the poll still reads")
	}

	/// Discord restarted under a new pid: a read of the old process still in flight is dropped.
	func testPidChangeDropsAnInFlightRead() {
		reader.rows[1] = inCallMuted
		reader.rows[2] = []
		processes.pids = [1]
		let gate = DispatchSemaphore(value: 0)
		reader.readGate = gate
		let queue = DispatchQueue(label: "test.discord-read")
		let row = DiscordFunctionRow(reader: reader, workspace: processes, activity: activity,
									 scheduler: scheduler, readQueue: queue)
		scheduler.advance(by: 0)   // the read of pid 1 starts and waits on the gate
		processes.replace(with: [2])
		gate.signal()
		queue.sync {}
		RunLoop.main.run(until: Date().addingTimeInterval(0.05))
		XCTAssertEqual(row.state, .notInCall, "the old process's read must not land")
	}

	/// Discord's windows can post bursts of notifications: reads keep a 250 ms gap, and
	/// a burst right after a read is one read once the gap has passed.
	func testBurstOfNotificationsIsOneReadAfterTheGap() {
		let row = makeRunningRow(labels: inCallMuteOn)
		let reads = reader.readCount
		reader.rows[pid] = inCallMuted
		for i in 0..<20 {
			reader.emit(pid: pid, notification: i.isMultiple(of: 2) ? kAXCreatedNotification : kAXTitleChangedNotification,
						role: "AXButton")
			scheduler.advance(by: 10)
		}
		XCTAssertEqual(reader.readCount, reads, "still inside the gap")
		scheduler.advance(to: DiscordFunctionRow.minReadGapMs)
		XCTAssertEqual(reader.readCount, reads + 1)
		XCTAssertEqual(row.state.mic, .muted)
		scheduler.advance(by: 1_000)
		XCTAssertEqual(reader.readCount, reads + 1)
	}

	/// Outside a call, Discord's other windows coming and going trigger no reads.
	func testDestroyWhileNotInCallReadsNothing() {
		let row = makeRunningRow(labels: [])
		XCTAssertFalse(row.state.inCall)
		let reads = reader.readCount
		for _ in 0..<5 {
			reader.emit(pid: pid, notification: kAXUIElementDestroyedNotification, role: nil)
		}
		scheduler.advance(by: 1_000)
		XCTAssertEqual(reader.readCount, reads)
	}

	/// After a quiet spell of at least the gap, a notification is read on the next
	/// run-loop turn, with no extra wait.
	func testNotificationAfterAQuietSpellIsReadAtOnce() {
		let row = makeRunningRow(labels: inCallMuteOn)
		scheduler.advance(by: DiscordFunctionRow.minReadGapMs)
		let reads = reader.readCount
		reader.rows[pid] = inCallMuted
		reader.emit(pid: pid, role: "AXButton")
		scheduler.advance(by: 0)
		XCTAssertEqual(reader.readCount, reads + 1)
		XCTAssertEqual(row.state.mic, .muted)
	}

	/// Accessibility switched off while Discord runs: the poll notices, drops the
	/// observers and the buttons, and reports "not in a call"; switched on, it comes back.
	func testRevokedAccessibilityClearsTheState() {
		let row = makeRunningRow(labels: inCallMuteOn)
		setActive(true)
		settle()
		XCTAssertEqual(reader.activeObserverCount, 1)

		reader.trusted = false
		scheduler.advance(by: DiscordFunctionRow.pollIntervalMs)
		XCTAssertEqual(row.state, .notInCall)
		XCTAssertEqual(reader.activeObserverCount, 0)
		XCTAssertNil(row.button(.mute))
		XCTAssertTrue(row.isPolling, "keeps checking, so it notices the permission coming back")

		reader.trusted = true
		scheduler.advance(by: DiscordFunctionRow.pollIntervalMs)
		settle()
		XCTAssertEqual(reader.activeObserverCount, 1)
		XCTAssertEqual(row.state.mic, .live)
	}

	func testReadingNeverPresses() {
		_ = makeRunningRow(labels: inCallMuteOn)
		setActive(true)
		scheduler.advance(by: 20_000)
		XCTAssertTrue(reader.pressed.isEmpty)
	}

}
