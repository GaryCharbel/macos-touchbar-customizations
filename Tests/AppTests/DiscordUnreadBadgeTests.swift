//
//  DiscordUnreadBadgeTests.swift
//  AppTests
//
//  Discord's unread badge from its Dock item: parsed, polled only while the row is
//  active, the widget is on the row and Discord runs, re-found after the item goes.
//  Fakes only: the real Dock is never read.
//

import Combine
import XCTest
@testable import TouchbarCustomizations

/// A stand-in Dock: one optional Discord item whose status label tests set.
private final class FakeDockBadgeReader: DockBadgeReading {

	var trusted = true
	/// Whether the Dock has a Discord item to find.
	var inDock = true
	/// The item's `AXStatusLabel`.
	var label: String?

	private(set) var findCount = 0
	private(set) var readCount = 0
	private(set) var observeCount = 0
	private var destroyedHandlers: [Int: () -> Void] = [:]
	private var nextID = 0
	/// Items handed out; reading one no longer current reads `.gone`.
	private var currentItem: NSObject?

	var activeObserverCount: Int { destroyedHandlers.count }

	func isTrusted() -> Bool {
		return trusted
	}

	func findDiscordDockItem() -> DockItemRef? {
		findCount += 1
		guard inDock else {
			return nil
		}
		let item = NSObject()
		currentItem = item
		return DockItemRef(element: item)
	}

	func statusLabel(of item: DockItemRef) -> DockLabelRead {
		readCount += 1
		guard let currentItem, item.element === currentItem else {
			return .gone
		}
		return .label(label)
	}

	func observeDestroyed(_ item: DockItemRef, _ onDestroyed: @escaping () -> Void) -> AnyCancellable? {
		observeCount += 1
		let id = nextID
		nextID += 1
		destroyedHandlers[id] = onDestroyed
		return AnyCancellable { [weak self] in
			self?.destroyedHandlers[id] = nil
		}
	}

	/// The Dock drops the item (Dock restart, Discord quit and not kept).
	func destroyItem() {
		currentItem = nil
		destroyedHandlers.values.forEach { $0() }
	}

}

final class DiscordUnreadBadgeTests: XCTestCase {

	private let pid: pid_t = 4343

	private var reader: FakeDockBadgeReader!
	private var processes: FakeDiscordProcesses!
	private var activity: RowActivity!
	private var scheduler: FakeBuddyScheduler!

	override func setUp() {
		super.setUp()
		reader = FakeDockBadgeReader()
		processes = FakeDiscordProcesses()
		activity = RowActivity(notificationCenter: NotificationCenter())
		scheduler = FakeBuddyScheduler()
	}

	private func setActive(_ active: Bool) {
		activity.update(rowVisible: active, locked: false, screensAsleep: false, touchBarAvailable: true)
	}

	/// The widget sets `isOnRow`; tests do it for it unless `onRow` is false.
	private func makeBadge(onRow: Bool = true, readQueue: DispatchQueue? = nil) -> DiscordUnreadBadge {
		let badge = DiscordUnreadBadge(reader: reader, activity: activity, scheduler: scheduler,
									   workspace: processes, readQueue: readQueue)
		badge.isOnRow = onRow
		return badge
	}

	/// Runs the main run loop until `condition` holds or 2 s pass.
	private func spinMain(until condition: () -> Bool) {
		let deadline = Date().addingTimeInterval(2)
		while !condition() && Date() < deadline {
			RunLoop.main.run(until: Date().addingTimeInterval(0.01))
		}
	}

	/// Row active, Discord running, first read done.
	private func makeRunningBadge() -> DiscordUnreadBadge {
		processes.pids = [pid]
		setActive(true)
		let badge = makeBadge()
		scheduler.advance(by: 0)
		return badge
	}

	// MARK: Parsing

	func testParsesDotNumberAndNil() {
		XCTAssertEqual(DiscordBadge.parse(nil), .none)
		XCTAssertEqual(DiscordBadge.parse(""), .none)
		XCTAssertEqual(DiscordBadge.parse("•"), .unread)
		XCTAssertEqual(DiscordBadge.parse("3"), .mentions(3))
		XCTAssertEqual(DiscordBadge.parse("0"), .unread, "not a positive integer")
		XCTAssertEqual(DiscordBadge.parse("-2"), .unread)
		XCTAssertEqual(DiscordBadge.parse("new"), .unread)
		XCTAssertNil(DiscordBadge.none.text)
		XCTAssertNil(DiscordBadge.unread.text, "the dot is drawn, not written")
		XCTAssertEqual(DiscordBadge.mentions(1).text, "1")
		XCTAssertEqual(DiscordBadge.mentions(9).text, "9")
	}

	func testNinePlus() {
		XCTAssertEqual(DiscordBadge.parse("10"), .mentions(10))
		XCTAssertEqual(DiscordBadge.mentions(10).text, "9+")
		XCTAssertEqual(DiscordBadge.mentions(250).text, "9+")
		XCTAssertEqual(DiscordBadge.parse("99+"), .mentions(99), "a capped count")
		XCTAssertEqual(DiscordBadge.parse("99+").text, "9+")
		XCTAssertEqual(DiscordBadge.parse(" 3 "), .mentions(3), "whitespace is trimmed")
		XCTAssertEqual(DiscordBadge.parse("+"), .unread)
		XCTAssertEqual(DiscordBadge.parse("0+"), .unread)
	}

	func testDockItemMatching() {
		XCTAssertTrue(LiveDockBadgeReader.isDiscordDockItem(subrole: "AXApplicationDockItem", title: "Discord", url: nil))
		XCTAssertTrue(LiveDockBadgeReader.isDiscordDockItem(subrole: "AXApplicationDockItem", title: "Other",
															url: URL(fileURLWithPath: "/Applications/Discord.app")))
		XCTAssertFalse(LiveDockBadgeReader.isDiscordDockItem(subrole: "AXFolderDockItem", title: "Discord", url: nil))
		XCTAssertFalse(LiveDockBadgeReader.isDiscordDockItem(subrole: "AXApplicationDockItem", title: "Discordia",
															 url: URL(fileURLWithPath: "/Applications/Discordia.app")))
		XCTAssertFalse(LiveDockBadgeReader.isDiscordDockItem(subrole: nil, title: nil, url: nil))
	}

	// MARK: Polling

	func testPollsEveryIntervalWhileActive() {
		reader.label = "•"
		let badge = makeRunningBadge()
		XCTAssertEqual(badge.badge, .unread)
		XCTAssertEqual(reader.readCount, 1)
		scheduler.advance(by: 5_000)
		XCTAssertEqual(reader.readCount, 2)
		XCTAssertEqual(reader.findCount, 1, "the Dock item is found once")
	}

	func testPollStopsWhenRowInactive() {
		reader.label = "2"
		let badge = makeRunningBadge()
		XCTAssertEqual(badge.badge, .mentions(2))

		setActive(false)
		let readsBefore = reader.readCount
		scheduler.advance(by: 30_000)
		XCTAssertEqual(reader.readCount, readsBefore)
		XCTAssertEqual(scheduler.pendingCount, 0, "no timer while the row is inactive")

		reader.label = "3"
		setActive(true)
		scheduler.advance(by: 0)
		XCTAssertEqual(badge.badge, .mentions(3), "reads at once when the row comes back")
	}

	func testPollStopsWhenWidgetLeavesRow() {
		let badge = makeRunningBadge()
		badge.isOnRow = false
		let readsBefore = reader.readCount
		scheduler.advance(by: 30_000)
		XCTAssertEqual(reader.readCount, readsBefore)
	}

	func testPollStopsWhenDiscordQuits() {
		reader.label = "•"
		let badge = makeRunningBadge()
		XCTAssertEqual(reader.activeObserverCount, 1)

		processes.quitAll()
		XCTAssertEqual(badge.badge, .none)
		XCTAssertEqual(reader.activeObserverCount, 0, "the destroyed observer goes with Discord")
		let readsBefore = reader.readCount
		scheduler.advance(by: 30_000)
		XCTAssertEqual(reader.readCount, readsBefore)
		XCTAssertEqual(scheduler.pendingCount, 0)

		processes.launch(pid)
		scheduler.advance(by: 0)
		XCTAssertEqual(badge.badge, .unread)
	}

	func testNoPollUntilOnRow() {
		processes.pids = [pid]
		setActive(true)
		let badge = DiscordUnreadBadge(reader: reader, activity: activity, scheduler: scheduler,
									   workspace: processes, readQueue: nil)
		XCTAssertFalse(badge.isOnRow, "fails safe: the widget says when it is on the row")
		scheduler.advance(by: 30_000)
		XCTAssertEqual(reader.findCount, 0)

		reader.label = "•"
		badge.isOnRow = true
		scheduler.advance(by: 0)
		XCTAssertEqual(badge.badge, .unread)
	}

	func testPollSkipsWhileReadInFlight() {
		let queue = DispatchQueue(label: "test.dock-badge")
		reader.label = "2"
		processes.pids = [pid]
		setActive(true)
		queue.suspend()
		let badge = makeBadge(readQueue: queue)
		scheduler.advance(by: 0)
		scheduler.advance(by: 5_000)
		scheduler.advance(by: 5_000)
		queue.resume()
		spinMain { badge.badge == .mentions(2) }
		XCTAssertEqual(badge.badge, .mentions(2))
		XCTAssertEqual(reader.findCount, 1, "polls while a read is pending are skipped")
		XCTAssertEqual(reader.readCount, 1)

		scheduler.advance(by: 5_000)
		spinMain { reader.readCount == 2 }
		XCTAssertEqual(reader.readCount, 2, "the next poll reads once the first read is done")
	}

	func testReadInFlightDroppedWhenPollingStops() {
		let queue = DispatchQueue(label: "test.dock-badge")
		reader.label = "•"
		processes.pids = [pid]
		setActive(true)
		queue.suspend()
		let badge = makeBadge(readQueue: queue)
		var seen: [DiscordBadge] = []
		badge.onChange = { seen.append($0) }
		scheduler.advance(by: 0)

		setActive(false)
		queue.resume()
		queue.sync {}
		spinMain { reader.activeObserverCount == 0 && reader.observeCount == 1 }
		RunLoop.main.run(until: Date().addingTimeInterval(0.05))

		XCTAssertEqual(reader.observeCount, 1, "the read ran")
		XCTAssertEqual(reader.activeObserverCount, 0, "its destroyed observer is cancelled")
		XCTAssertEqual(badge.badge, .none, "its result is dropped")
		XCTAssertEqual(seen, [])

		setActive(true)
		scheduler.advance(by: 0)
		spinMain { badge.badge == .unread }
		XCTAssertEqual(badge.badge, .unread, "a stopped read does not block the next one")
	}

	func testNoPollBeforeDiscordRuns() {
		setActive(true)
		_ = makeBadge()
		scheduler.advance(by: 30_000)
		XCTAssertEqual(reader.readCount, 0)
		XCTAssertEqual(reader.findCount, 0)
	}

	func testDockItemRefoundAfterDestroy() {
		reader.label = "•"
		let badge = makeRunningBadge()
		XCTAssertEqual(reader.findCount, 1)

		reader.destroyItem()
		XCTAssertEqual(reader.activeObserverCount, 0)
		reader.label = "4"
		scheduler.advance(by: 5_000)
		XCTAssertEqual(reader.findCount, 2)
		XCTAssertEqual(badge.badge, .mentions(4))
		XCTAssertEqual(reader.activeObserverCount, 1)
	}

	func testDockItemRefoundAfterFailedRead() {
		reader.label = "•"
		let badge = makeRunningBadge()
		// The item stops answering without a destroyed notification.
		_ = reader.findDiscordDockItem()
		reader.label = "5"
		scheduler.advance(by: 5_000)
		XCTAssertEqual(reader.findCount, 3, "one find by the test, one re-find by the badge")
		XCTAssertEqual(badge.badge, .mentions(5))
		XCTAssertEqual(reader.activeObserverCount, 1, "the old item's observer is replaced")
	}

	func testNotInDockMeansNoBadge() {
		reader.inDock = false
		reader.label = "7"
		let badge = makeRunningBadge()
		XCTAssertEqual(badge.badge, .none)
		XCTAssertEqual(reader.readCount, 0)
		scheduler.advance(by: 5_000)
		XCTAssertEqual(badge.badge, .none)

		reader.inDock = true
		scheduler.advance(by: 5_000)
		XCTAssertEqual(badge.badge, .mentions(7), "found once Discord is in the Dock")
	}

	func testNoAccessibilityMeansNoBadge() {
		reader.trusted = false
		reader.label = "•"
		let badge = makeRunningBadge()
		scheduler.advance(by: 10_000)
		XCTAssertEqual(badge.badge, .none)
		XCTAssertEqual(reader.findCount, 0)
		XCTAssertEqual(reader.readCount, 0)
	}

	func testReportsOnlyOnChange() {
		reader.label = nil
		let badge = makeRunningBadge()
		var seen: [DiscordBadge] = []
		badge.onChange = { seen.append($0) }

		scheduler.advance(by: 5_000)
		reader.label = "•"
		scheduler.advance(by: 5_000)
		scheduler.advance(by: 5_000)
		reader.label = "1"
		scheduler.advance(by: 5_000)
		reader.label = "1"
		scheduler.advance(by: 5_000)
		reader.label = nil
		scheduler.advance(by: 5_000)

		XCTAssertEqual(seen, [.unread, .mentions(1), .none])
	}

	func testDefaultReaderIsInertUnderTests() {
		let reader = LiveDockBadgeReader.makeDefault()
		XCTAssertFalse(reader.isTrusted())
		XCTAssertNil(reader.findDiscordDockItem())
	}

}
