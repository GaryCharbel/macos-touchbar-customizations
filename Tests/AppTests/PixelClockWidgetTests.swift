//
//  PixelClockWidgetTests.swift
//  AppTests
//
//  The clock gets its own RowActivity, notification centre, clock and calendar,
//  so nothing waits for real seconds or reaches the app's shared state.
//

import XCTest
import PockKit
@testable import TouchbarCustomizations

final class PixelClockWidgetTests: XCTestCase {

	private var center: NotificationCenter!
	private var activity: RowActivity!
	private var current: Date!
	private var calendar: Calendar!

	override func setUp() {
		super.setUp()
		_ = makeIsolatedDefaults(for: self)
		center = NotificationCenter()
		activity = RowActivity(notificationCenter: NotificationCenter())
		calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "UTC")!
		current = at(20, 28, 2, fraction: 0.4)
	}

	private func at(_ hour: Int, _ minute: Int, _ second: Int, fraction: Double = 0) -> Date {
		let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: hour, minute: minute, second: second))!
		return date.addingTimeInterval(fraction)
	}

	/// Off-screen windows standing in for the Touch Bar's; never ordered front.
	private var windows: [NSWindow] = []

	override func tearDown() {
		windows.forEach { $0.contentView?.subviews.forEach { $0.removeFromSuperview() } }
		windows = []
		super.tearDown()
	}

	/// Puts the widget's view in a window, as the row does when it shows the item.
	private func putOnScreen(_ widget: PixelClockWidget) {
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 30), styleMask: [.borderless],
							  backing: .buffered, defer: true)
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(widget.view)
		windows.append(window)
	}

	/// On the row (in a window) unless a test says otherwise.
	private func makeWidget(onScreen: Bool = true) -> PixelClockWidget {
		let widget = PixelClockWidget(activity: activity,
									  now: { [unowned self] in self.current },
									  calendar: calendar,
									  uses24Hour: { true },
									  notificationCenter: center)
		if onScreen {
			putOnScreen(widget)
		}
		return widget
	}

	private func setActive(_ active: Bool) {
		activity.update(rowVisible: active, locked: false, screensAsleep: false, touchBarAvailable: true)
	}

	func testLabelledClock() {
		let widget = makeWidget()
		XCTAssertEqual(widget.customizationLabel, "Clock")
		XCTAssertEqual(PixelClockWidget.identifier, BuiltInWidgets.clockIdentifier)
	}

	func testFixedSizeView() throws {
		let widget = makeWidget()
		let view = try XCTUnwrap(widget.view)
		XCTAssertFalse(view.translatesAutoresizingMaskIntoConstraints)
		view.layoutSubtreeIfNeeded()
		// 135 pt: the digits fill x 0-131 and leave a 4 pt right margin.
		XCTAssertEqual(view.fittingSize, NSSize(width: 135, height: 30))
		XCTAssertEqual(widget.mainView.frame, NSRect(x: 0, y: 7, width: 93, height: 15))
		XCTAssertEqual(widget.secondsView.frame, NSRect(x: 97, y: 7, width: 34, height: 10))
		XCTAssertEqual(widget.mainView.imageScaling, .scaleNone)
		XCTAssertEqual(widget.secondsView.imageScaling, .scaleNone)
	}

	/// A cached row never shows an empty clock: it draws once even while inactive.
	func testDrawsOnCreationWhileInactive() {
		let widget = makeWidget()
		XCTAssertFalse(activity.isActive)
		XCTAssertEqual(widget.lastMain, "20:28")
		XCTAssertEqual(widget.lastSeconds, ":02")
		XCTAssertNotNil(widget.mainView.image)
		XCTAssertNotNil(widget.secondsView.image)
		XCTAssertNil(widget.timer)
	}

	func testTimerStopsWhenRowInactive() throws {
		setActive(true)
		let widget = makeWidget()
		let first = try XCTUnwrap(widget.timer)
		XCTAssertTrue(first.isValid)
		XCTAssertEqual(first.fireDate, at(20, 28, 3), "fires on the next whole second")
		XCTAssertEqual(first.tolerance, 0.1)

		setActive(false)
		XCTAssertNil(widget.timer)
		XCTAssertFalse(first.isValid)

		current = at(20, 31, 47, fraction: 0.9)
		setActive(true)
		let second = try XCTUnwrap(widget.timer)
		XCTAssertTrue(second.isValid)
		XCTAssertEqual(second.fireDate, at(20, 31, 48))
		XCTAssertEqual(widget.lastSeconds, ":47", "redrawn at once")
		XCTAssertEqual(widget.lastMain, "20:31")
	}

	/// Customize creates (and the row caches) every allowed widget: one that is not on
	/// the row, or was removed from it, never ticks, even while the row is active.
	func testTicksOnlyWhileActiveAndInAWindow() throws {
		setActive(true)
		let widget = makeWidget(onScreen: false)
		XCTAssertNil(widget.timer, "active but not in a window")
		putOnScreen(widget)
		let first = try XCTUnwrap(widget.timer, "in a window and active: ticks")
		XCTAssertTrue(first.isValid)
		setActive(false)
		XCTAssertNil(widget.timer)
		setActive(true)
		let second = try XCTUnwrap(widget.timer)
		widget.view.removeFromSuperview()
		XCTAssertNil(widget.timer, "removed from the window: stops")
		XCTAssertFalse(second.isValid)
		current = at(20, 40, 0)
		center.post(name: .NSSystemClockDidChange, object: nil)
		XCTAssertNil(widget.timer, "a clock change off the row redraws but does not re-arm")
		XCTAssertEqual(widget.lastMain, "20:40")
	}

	/// A clock off the row does not tick, so the Customize palette asks it to redraw first.
	func testPrepareForCustomizationRedraws() {
		let widget = makeWidget(onScreen: false)
		XCTAssertEqual(widget.lastMain, "20:28")
		current = at(21, 5, 9)
		widget.prepareForCustomization()
		XCTAssertEqual(widget.lastMain, "21:05")
		XCTAssertEqual(widget.lastSeconds, ":09")
		XCTAssertNil(widget.timer, "redraws without starting to tick")
	}

	func testTickRedrawsAndReArms() throws {
		setActive(true)
		let widget = makeWidget()
		current = at(20, 29, 0, fraction: 0.05)
		try XCTUnwrap(widget.timer).fire()
		XCTAssertEqual(widget.lastMain, "20:29")
		XCTAssertEqual(widget.lastSeconds, ":00")
		let next = try XCTUnwrap(widget.timer)
		XCTAssertTrue(next.isValid)
		XCTAssertEqual(next.fireDate, at(20, 29, 1))
	}

	/// The minutes image is only rebuilt when the minutes change.
	func testRedrawsOnlyWhatChanged() throws {
		setActive(true)
		let widget = makeWidget()
		let mainImage = widget.mainView.image
		let secondsImage = widget.secondsView.image
		current = at(20, 28, 3)
		try XCTUnwrap(widget.timer).fire()
		XCTAssertTrue(widget.mainView.image === mainImage)
		XCTAssertFalse(widget.secondsView.image === secondsImage)
	}

	func testTimerIsReleasedWithTheWidget() throws {
		setActive(true)
		weak var weakWidget: PixelClockWidget?
		var timer: Timer?
		autoreleasepool {
			let widget = makeWidget()
			weakWidget = widget
			timer = widget.timer
		}
		XCTAssertNil(weakWidget, "the timer must not keep the widget alive")
		XCTAssertFalse(try XCTUnwrap(timer).isValid)
	}

	func testClockChangeRedrawsImmediately() throws {
		setActive(true)
		let widget = makeWidget()
		let old = try XCTUnwrap(widget.timer)
		current = at(7, 15, 30, fraction: 0.5)
		center.post(name: .NSSystemClockDidChange, object: nil)
		XCTAssertEqual(widget.lastMain, "07:15")
		XCTAssertEqual(widget.lastSeconds, ":30")
		XCTAssertFalse(old.isValid)
		XCTAssertEqual(widget.timer?.fireDate, at(7, 15, 31))
	}

	func testClockChangeWhileInactiveKeepsTheTimerOff() {
		let widget = makeWidget()
		current = at(7, 15, 30)
		center.post(name: .NSSystemClockDidChange, object: nil)
		XCTAssertEqual(widget.lastMain, "07:15")
		XCTAssertNil(widget.timer)
	}

	func testFollowsTheTwelveHourSetting() {
		var uses24 = true
		let widget = PixelClockWidget(activity: activity, now: { [unowned self] in self.current },
									  calendar: calendar, uses24Hour: { uses24 }, notificationCenter: center)
		putOnScreen(widget)
		XCTAssertEqual(widget.lastMain, "20:28")
		uses24 = false
		center.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
		XCTAssertEqual(widget.lastMain, "8:28")
		setActive(true)
		XCTAssertEqual(widget.lastMain, "8:28")
		// Also re-read when the minute changes, in case the switch posts nothing.
		uses24 = true
		current = at(20, 29, 0)
		widget.timer?.fire()
		XCTAssertEqual(widget.lastMain, "20:29")
	}

	func testRegistered() {
		let row = BuiltInWidgets.defaultRow(registered: BuiltInWidgets.all.map(\.bundleIdentifier), disabled: [])
		XCTAssertEqual(row.last?.rawValue, BuiltInWidgets.identifier("clock"))
		XCTAssertEqual(BuiltInWidgets.clockIdentifier, "com.garycharbel.touchbar-customizations.clock")
		let info = BuiltInWidgets.all.first { $0.bundleIdentifier == BuiltInWidgets.clockIdentifier }
		XCTAssertEqual(info?.name, "Clock")
		XCTAssertNil(info?.preferencesClass)
		XCTAssertTrue(info?.principalClass === PixelClockWidget.self)
	}

	// MARK: Date

	private func on(day: Int, _ hour: Int, _ minute: Int, _ second: Int) -> Date {
		calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
	}

	func testDateViewFrame() {
		let widget = makeWidget()
		let frame = widget.dateView.frame
		XCTAssertGreaterThanOrEqual(frame.minX, 97)
		XCTAssertLessThanOrEqual(frame.maxX, 135)
		XCTAssertEqual(frame.maxX, 131, "right-aligned to the seconds")
		XCTAssertGreaterThanOrEqual(frame.minY, 19, "2 pt above the seconds")
		XCTAssertLessThanOrEqual(frame.maxY, 29)
		XCTAssertFalse(frame.intersects(widget.mainView.frame))
		XCTAssertFalse(frame.intersects(widget.secondsView.frame))
		widget.view.layoutSubtreeIfNeeded()
		XCTAssertEqual(widget.view.fittingSize, NSSize(width: 135, height: 30), "the clock does not get wider")
	}

	func testDateRedrawsOnlyWhenDayChanges() throws {
		current = on(day: 21, 23, 59, 58)
		let widget = makeWidget()
		setActive(true)
		XCTAssertEqual(widget.lastDate, "MON 21")
		XCTAssertEqual(widget.dateRedraws, 1)
		current = on(day: 21, 23, 59, 59)
		try XCTUnwrap(widget.timer).fire()
		XCTAssertEqual(widget.dateRedraws, 1)
		current = on(day: 22, 0, 0, 0)
		try XCTUnwrap(widget.timer).fire()
		XCTAssertEqual(widget.lastDate, "TUE 22")
		XCTAssertEqual(widget.dateRedraws, 2)
		current = on(day: 22, 0, 0, 1)
		try XCTUnwrap(widget.timer).fire()
		XCTAssertEqual(widget.dateRedraws, 2)
	}

	func testDateIsCurrentAfterMidnightWhileInactive() {
		current = on(day: 21, 23, 59, 50)
		let widget = makeWidget()
		setActive(true)
		setActive(false)
		current = on(day: 23, 8, 0, 0)   // slept through midnight
		setActive(true)
		XCTAssertEqual(widget.lastDate, "WED 23")
	}

	func testAccessibilityIncludesDate() {
		current = on(day: 21, 9, 5, 7)
		let widget = makeWidget()
		let value = widget.view.accessibilityValue() as? String
		XCTAssertTrue(value?.contains("MON 21") == true, value ?? "nil")
	}

	/// Opt-in: with BATTERY_PREVIEW_DIR set (xcodebuild passes TEST_RUNNER_BATTERY_PREVIEW_DIR
	/// through to the test process as BATTERY_PREVIEW_DIR) the full clock is written as
	/// clock-with-date.png at 2 px per pt on black. Otherwise nothing is written.
	func testClockWithDateRenders() throws {
		current = on(day: 21, 20, 28, 2)
		let widget = makeWidget()
		widget.view.layoutSubtreeIfNeeded()
		let rep = try XCTUnwrap(widget.view.bitmapImageRepForCachingDisplay(in: widget.view.bounds))
		widget.view.cacheDisplay(in: widget.view.bounds, to: rep)
		let ctx = try XCTUnwrap(CGContext(data: nil, width: 270, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
										  space: CGColorSpace(name: CGColorSpace.sRGB)!,
										  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
		ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
		ctx.fill(CGRect(x: 0, y: 0, width: 270, height: 60))
		ctx.draw(try XCTUnwrap(rep.cgImage), in: CGRect(x: 0, y: 0, width: 270, height: 60))
		let png = try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(ctx.makeImage())).representation(using: .png, properties: [:]))
		XCTAssertGreaterThan(png.count, 100)
		if let dir = ProcessInfo.processInfo.environment["BATTERY_PREVIEW_DIR"] {
			try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
			try png.write(to: URL(fileURLWithPath: dir + "/clock-with-date.png"))
		}
	}
}
