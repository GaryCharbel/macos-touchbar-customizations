//
//  BatteryWidgetTests.swift
//  AppTests
//
//  The Battery widget against a fake source, a private row activity and a fake
//  scheduler. Nothing reaches IOKit except the one cancel test on the real source.
//

import Combine
import PockKit
import XCTest
@testable import TouchbarCustomizations

final class FakeBatterySource: BatteryReading {

	var state: BatteryState
	private(set) var readCount = 0
	private(set) var observeCount = 0
	private var handlers: [Int: (BatteryState) -> Void] = [:]
	private var nextID = 0
	var observerCount: Int { handlers.count }

	init(_ state: BatteryState = BatteryState(hasBattery: true, percent: 64, isCharging: false, isOnAC: false)) {
		self.state = state
	}

	func read() -> BatteryState {
		readCount += 1
		return state
	}

	func observe(_ handler: @escaping (BatteryState) -> Void) -> AnyCancellable {
		observeCount += 1
		let id = nextID
		nextID += 1
		handlers[id] = handler
		return AnyCancellable { [weak self] in self?.handlers.removeValue(forKey: id) }
	}

	func send(_ next: BatteryState) {
		state = next
		handlers.values.forEach { $0(next) }
	}
}

final class BatteryWidgetTests: XCTestCase {

	private var source: FakeBatterySource!
	private var activity: RowActivity!
	private var scheduler: FakeBuddyScheduler!
	private var center: NotificationCenter!
	private var accessibility: NotificationCenter!
	/// Whether the fake row has room for the percentage.
	private var hasRoom = true
	private var reduceMotion = false
	private var windows: [NSWindow] = []

	override func setUp() {
		super.setUp()
		center = NotificationCenter()
		accessibility = NotificationCenter()
		activity = RowActivity(notificationCenter: center)
		source = FakeBatterySource()
		scheduler = FakeBuddyScheduler()
		hasRoom = true
		reduceMotion = false
	}

	override func tearDown() {
		windows.forEach { $0.contentView?.subviews.forEach { $0.removeFromSuperview() } }
		windows = []
		super.tearDown()
	}

	private func makeWidget() -> BatteryWidget {
		let widget = BatteryWidget(source: source, activity: activity, scheduler: scheduler,
								   showsPercent: { [unowned self] in self.hasRoom },
								   reduceMotion: { [unowned self] in self.reduceMotion },
								   notificationCenter: center, accessibilityCenter: accessibility)
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 30), styleMask: [.borderless],
							  backing: .buffered, defer: true)
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(widget.view)
		windows.append(window)
		return widget
	}

	private func setActive(_ active: Bool) {
		activity.update(rowVisible: active, locked: false, screensAsleep: false, touchBarAvailable: true)
	}

	private func battery(_ percent: Int, onAC: Bool = false, charging: Bool = false) -> BatteryState {
		BatteryState(hasBattery: true, percent: percent, isCharging: charging, isOnAC: onAC)
	}

	func testNothingStartsAtInit() {
		let widget = makeWidget()
		XCTAssertEqual(source.readCount, 0)
		XCTAssertEqual(source.observeCount, 0)
		XCTAssertFalse(widget.isObserving)
		XCTAssertFalse(widget.isBlinking)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testStartsOnlyWhileRowActive() {
		let widget = makeWidget()
		setActive(true)
		XCTAssertTrue(widget.isObserving)
		XCTAssertEqual(source.observeCount, 1)
		XCTAssertEqual(source.readCount, 1)
		XCTAssertEqual(source.observerCount, 1)
		setActive(false)
		XCTAssertFalse(widget.isObserving)
		XCTAssertEqual(source.observerCount, 0)
		setActive(true)
		XCTAssertEqual(source.observeCount, 2)
	}

	func testNotStartedWithoutAWindow() {
		let widget = BatteryWidget(source: source, activity: activity, scheduler: scheduler,
								   showsPercent: { true }, reduceMotion: { false },
								   notificationCenter: center, accessibilityCenter: accessibility)
		setActive(true)
		XCTAssertFalse(widget.isObserving)
	}

	func testNoBatteryIsZeroWidth() {
		source.state = .none
		let widget = makeWidget()
		setActive(true)
		XCTAssertEqual(widget.width, 0)
	}

	func testWidthFollowsRoom() {
		let widget = makeWidget()
		setActive(true)
		XCTAssertEqual(widget.width, 74)
		hasRoom = false
		center.post(name: .shouldReloadRow, object: nil)
		XCTAssertEqual(widget.width, 24)
		XCTAssertEqual(widget.view.frame.width, 24)
		hasRoom = true
		center.post(name: .rowItemsDidChange, object: nil)
		XCTAssertEqual(widget.width, 74)
	}

	func testAnnouncedOnceAndOnlyAfterTheFirstRead() {
		let widget = makeWidget()
		XCTAssertFalse(widget.view.isAccessibilityElement(), "not before the first read")
		setActive(true)
		XCTAssertTrue(widget.view.isAccessibilityElement())
		let inner = widget.view.subviews.compactMap { $0 as? BatteryView }
		XCTAssertEqual(inner.count, 1)
		XCTAssertFalse(inner[0].isAccessibilityElement(), "the drawing is not a second element")
	}

	func testNoBatteryHidesTheAccessibilityElement() {
		source.state = .none
		let widget = makeWidget()
		setActive(true)
		XCTAssertFalse(widget.view.isAccessibilityElement())
	}

	func testPushedChangeRedraws() {
		let widget = makeWidget()
		setActive(true)
		source.send(battery(30))
		XCTAssertEqual(widget.state.percent, 30)
		source.send(battery(8))
		XCTAssertEqual(widget.look.tone, .critical)
	}

	func testCriticalBlinksOnlyWhileActiveAndMotionAllowed() {
		source.state = battery(7)
		let widget = makeWidget()
		setActive(true)
		XCTAssertTrue(widget.isBlinking)
		XCTAssertEqual(scheduler.pendingCount, 1)
		XCTAssertEqual(scheduler.pendingDelays, [1000])
		scheduler.advance(by: 1000)
		XCTAssertFalse(widget.blinkOn)
		XCTAssertEqual(scheduler.pendingCount, 1, "reschedules while critical")
		scheduler.advance(by: 1000)
		XCTAssertTrue(widget.blinkOn)

		setActive(false)
		XCTAssertFalse(widget.isBlinking)
		XCTAssertEqual(scheduler.pendingCount, 0)

		setActive(true)
		XCTAssertTrue(widget.isBlinking)
		reduceMotion = true
		accessibility.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
		XCTAssertFalse(widget.isBlinking)
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertTrue(widget.blinkOn, "steady red")
		XCTAssertEqual(widget.look.tone, .critical)
	}

	func testBlinkStopsWhenPlugIn() {
		source.state = battery(7)
		let widget = makeWidget()
		setActive(true)
		source.send(battery(7, onAC: true, charging: true))
		XCTAssertFalse(widget.isBlinking)
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertTrue(widget.blinkOn)
	}

	func testNoTimerWhenNormal() {
		let widget = makeWidget()
		setActive(true)
		XCTAssertFalse(widget.isBlinking)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testAccessibilityAndLabel() {
		let widget = makeWidget()
		setActive(true)
		XCTAssertEqual(widget.customizationLabel, "Battery")
		XCTAssertEqual(widget.view.accessibilityValue() as? String, BatteryLook.accessibilityValue(battery(64)))
		source.send(battery(15))
		XCTAssertEqual(widget.view.accessibilityValue() as? String, "Battery 15 percent, low")
	}

	func testWidgetIsReleasedAfterRunning() {
		weak var weakWidget: BatteryWidget?
		autoreleasepool {
			let widget = makeWidget()
			weakWidget = widget
			setActive(true)
			windows.forEach { $0.contentView?.subviews.forEach { $0.removeFromSuperview() } }
		}
		XCTAssertNil(weakWidget, "the observe closure must not retain the widget")
	}

	func testRealSourceObserveReleasesItsHandlerOnCancel() {
		final class Sentinel {}
		weak var weakSentinel: Sentinel?
		var token: AnyCancellable?
		autoreleasepool {
			let sentinel = Sentinel()
			weakSentinel = sentinel
			token = BatterySource.shared.observe { _ in _ = sentinel }
		}
		XCTAssertNotNil(weakSentinel, "alive while subscribed")
		token?.cancel()
		token = nil
		XCTAssertNil(weakSentinel, "released on cancel")
	}

	func testRegisteredInTheRegistry() {
		XCTAssertTrue(BuiltInWidgets.all.contains { $0.bundleIdentifier == BuiltInWidgets.batteryIdentifier && $0.name == "Battery" })
	}
}
