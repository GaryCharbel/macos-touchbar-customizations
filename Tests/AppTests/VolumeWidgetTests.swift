//
//  VolumeWidgetTests.swift
//  AppTests
//
//  The Volume widget against a fake output source, a private row activity, a fake
//  scheduler and an injected row budget. Touches go through `barTouched` and
//  `glyphTapped` (an `NSTouch` cannot be built in a test). Nothing reaches CoreAudio.
//

import Combine
import PockKit
import XCTest
@testable import TouchbarCustomizations

/// Records every call; `send` delivers a new state as the listener would.
final class FakeVolumeSource: OutputVolumeControlling {

	enum Call: Equatable {
		case setMuted(Bool)
		case setVolume(Float)
	}

	var state: OutputVolumeState
	var isMuted: Bool { state.isMuted }
	private(set) var calls: [Call] = []
	private(set) var observeVolumeCount = 0
	private var handlers: [Int: (OutputVolumeState) -> Void] = [:]
	private var nextID = 0
	var observerCount: Int { handlers.count }
	/// Delivered synchronously from `observeVolume`, as the real source's first refresh does.
	var deliverOnObserve: OutputVolumeState?

	init(volume: Float? = 0.5, muted: Bool = false, canMute: Bool = true, canSetVolume: Bool = true,
		 hasDevice: Bool = true, device: UInt32? = 10) {
		state = OutputVolumeState(hasDevice: hasDevice, isMuted: muted, canMute: canMute, volume: volume,
								  canSetVolume: canSetVolume, device: device)
	}

	func observe(_ handler: @escaping (Bool) -> Void) -> AnyCancellable {
		return AnyCancellable {}
	}

	func observeVolume(_ handler: @escaping (OutputVolumeState) -> Void) -> AnyCancellable {
		observeVolumeCount += 1
		let id = nextID
		nextID += 1
		handlers[id] = handler
		if let next = deliverOnObserve {
			deliverOnObserve = nil
			state = next
			handler(next)
		}
		return AnyCancellable { [weak self] in
			self?.handlers.removeValue(forKey: id)
		}
	}

	func setVolume(_ scalar: Float) {
		calls.append(.setVolume(scalar))
	}

	func setMuted(_ muted: Bool) {
		calls.append(.setMuted(muted))
	}

	func send(_ next: OutputVolumeState) {
		state = next
		handlers.values.forEach { $0(next) }
	}

	func send(volume: Float? = nil, muted: Bool? = nil, device: UInt32? = nil) {
		var next = state
		if let volume { next.volume = volume }
		if let muted { next.isMuted = muted }
		if let device { next.device = device }
		send(next)
	}
}

final class VolumeWidgetTests: XCTestCase {

	private var source: FakeVolumeSource!
	private var activity: RowActivity!
	private var scheduler: FakeBuddyScheduler!
	private var center: NotificationCenter!
	private var budget: (layout: LayoutStyle, widthWithoutVolume: CGFloat) = (.fullWidth, 861)
	private var windows: [NSWindow] = []

	override func setUp() {
		super.setUp()
		source = FakeVolumeSource()
		activity = RowActivity(notificationCenter: NotificationCenter())
		scheduler = FakeBuddyScheduler()
		center = NotificationCenter()
		budget = (.fullWidth, 861)
	}

	override func tearDown() {
		windows.forEach { $0.contentView?.subviews.forEach { $0.removeFromSuperview() } }
		windows = []
		super.tearDown()
	}

	private func makeWidget() -> VolumeWidget {
		return VolumeWidget(source: source, activity: activity, scheduler: scheduler,
							budget: { [unowned self] in self.budget }, notificationCenter: center)
	}

	private func setActive(_ active: Bool) {
		activity.update(rowVisible: active, locked: false, screensAsleep: false, touchBarAvailable: true)
	}

	private func putOnScreen(_ widget: VolumeWidget) {
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 30), styleMask: [.borderless],
							  backing: .buffered, defer: true)
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(widget.view)
		windows.append(window)
	}

	private func runningWidget() -> VolumeWidget {
		let widget = makeWidget()
		putOnScreen(widget)
		setActive(true)
		return widget
	}

	/// x in widget coordinates for a level on the wide bar.
	private func x(forLevel level: Int, barWidth: CGFloat = 94) -> CGFloat {
		return VolumeSteps.barStart + CGFloat(level) / 16 * barWidth
	}

	// MARK: Lifecycle

	func testNothingStartsAtInit() {
		let widget = makeWidget()
		XCTAssertEqual(source.observeVolumeCount, 0)
		XCTAssertFalse(widget.isRunning)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testStartsOnlyWhenActiveAndInWindow() {
		let widget = makeWidget()
		setActive(true)
		XCTAssertFalse(widget.isRunning, "active but not in a window")
		XCTAssertEqual(source.observeVolumeCount, 0)
		putOnScreen(widget)
		XCTAssertTrue(widget.isRunning)
		XCTAssertEqual(source.observerCount, 1)
		widget.barTouched(.began, x: x(forLevel: 12))
		XCTAssertTrue(widget.isRed)
		setActive(false)
		XCTAssertFalse(widget.isRunning)
		XCTAssertEqual(source.observerCount, 0, "the subscription is cancelled")
		XCTAssertFalse(widget.isRed, "red is cleared")
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testDrawsCurrentStateOnStartWithoutRed() {
		source = FakeVolumeSource(volume: 0.75)
		let widget = runningWidget()
		XCTAssertEqual(widget.shownLevel, 12)
		XCTAssertEqual(widget.barView.filledCount, 12)
		XCTAssertFalse(widget.isRed)
		XCTAssertEqual(widget.glyphRows, VolumeGlyphs.speaker(waves: 3))
	}

	// MARK: Mute

	func testTapGlyphTogglesMute() {
		let widget = runningWidget()
		widget.glyphTapped()
		XCTAssertEqual(source.calls, [.setMuted(true)])
		source.send(muted: true)
		widget.glyphTapped()
		XCTAssertEqual(source.calls, [.setMuted(true), .setMuted(false)])
	}

	func testTapGlyphDoesNothingWhenMuteUnavailable() {
		source = FakeVolumeSource(canMute: false)
		let widget = runningWidget()
		widget.glyphTapped()
		XCTAssertEqual(source.calls, [])
	}

	// MARK: Drag

	func testDragWritesOnlyOnStepChange() {
		source = FakeVolumeSource(volume: 0.25)
		let widget = runningWidget()
		widget.barTouched(.began, x: 77)
		widget.barTouched(.moved, x: 78)
		widget.barTouched(.moved, x: 79)
		XCTAssertEqual(source.calls, [.setVolume(0.5)])
		XCTAssertEqual(widget.shownLevel, 8)
		widget.barTouched(.moved, x: x(forLevel: 9))
		XCTAssertEqual(source.calls, [.setVolume(0.5), .setVolume(0.5625)])
		XCTAssertEqual(widget.glyphRows, VolumeGlyphs.speaker(waves: 2))
	}

	func testFullSweepWritesAtMostSeventeenTimes() {
		source = FakeVolumeSource(volume: 0.5)
		let widget = runningWidget()
		widget.barTouched(.began, x: 0)
		for step in 0...200 {
			widget.barTouched(.moved, x: CGFloat(step))
		}
		widget.barTouched(.ended, x: 200)
		XCTAssertLessThanOrEqual(source.calls.count, 17)
		XCTAssertEqual(source.calls.last, .setVolume(1))
	}

	func testDragWhileMutedUnmutesFirst() {
		source = FakeVolumeSource(volume: 0.25, muted: true)
		let widget = runningWidget()
		widget.barTouched(.began, x: 77)
		XCTAssertEqual(source.calls, [.setMuted(false), .setVolume(0.5)])
		XCTAssertEqual(widget.barView.filledColor, Palette.red, "red from lavender, not from the muted dim violet")
	}

	func testReachingZeroDoesNotMute() {
		let widget = runningWidget()
		widget.barTouched(.began, x: 0)
		XCTAssertEqual(source.calls, [.setVolume(0)])
	}

	func testListenerValuesIgnoredDuringDrag() {
		let widget = runningWidget()
		widget.barTouched(.began, x: x(forLevel: 12))
		XCTAssertEqual(widget.shownLevel, 12)
		source.send(volume: 0.2)
		XCTAssertEqual(widget.shownLevel, 12, "the finger wins")
		widget.barTouched(.ended, x: x(forLevel: 12))
		XCTAssertEqual(widget.shownLevel, 12, "a stale echo does not step the bar back on lift")
		XCTAssertEqual(widget.barView.accessibilityValue() as? String, "75%")
	}

	func testDeviceSwitchDuringDragIsAppliedOnLift() {
		let widget = runningWidget()
		widget.barTouched(.began, x: x(forLevel: 12))
		source.send(volume: 0.2, device: 20)
		XCTAssertEqual(widget.shownLevel, 12, "the finger wins while down")
		widget.barTouched(.ended, x: x(forLevel: 12))
		XCTAssertEqual(widget.shownLevel, 3, "the new device's level shows on lift")
	}

	/// The real source re-reads synchronously when the widget subscribes; a volume changed
	/// while the widget was off (native strip, lock) is adopted without red.
	func testStartAdoptsChangedVolumeWithoutRed() {
		source = FakeVolumeSource(volume: 0.3)
		let widget = makeWidget()
		var fresh = source.state
		fresh.volume = 0.8
		source.deliverOnObserve = fresh
		putOnScreen(widget)
		setActive(true)
		XCTAssertTrue(widget.isRunning)
		XCTAssertFalse(widget.isRed)
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertEqual(widget.shownLevel, 13)
	}

	/// A touch whose end never arrived: the next touch-down cancels it first.
	func testLostTouchIsCancelledByTheNextTouch() {
		let bar = VolumeBarView(frame: NSRect(x: 26, y: 0, width: 98, height: 30))
		var reported: [(VolumeTouchPhase, CGFloat)] = []
		bar.onTouch = { reported.append(($0, $1)) }
		let first = NSString(string: "first")
		let second = NSString(string: "second")
		bar.touchBegan(identity: first, x: 10, touching: [first])
		bar.touchMoved(identity: first, x: 20)
		bar.touchBegan(identity: second, x: 40, touching: [second])
		XCTAssertEqual(reported.map(\.0), [.began, .moved, .cancelled, .began])
		XCTAssertEqual(reported.map(\.1), [36, 46, 46, 66], "widget coordinates")
		bar.touchMoved(identity: first, x: 50)
		XCTAssertEqual(reported.count, 4, "the lost touch is no longer tracked")
		bar.touchEnded(identity: second, x: 45, cancelled: false)
		XCTAssertEqual(reported.last?.0, .ended)
	}

	func testSecondFingerIsIgnoredWhileTheFirstIsDown() {
		let bar = VolumeBarView(frame: NSRect(x: 26, y: 0, width: 98, height: 30))
		var phases: [VolumeTouchPhase] = []
		bar.onTouch = { phase, _ in phases.append(phase) }
		let first = NSString(string: "first")
		let second = NSString(string: "second")
		bar.touchBegan(identity: first, x: 10, touching: [first])
		bar.touchBegan(identity: second, x: 40, touching: [first, second])
		bar.touchEnded(identity: second, x: 40, cancelled: false)
		XCTAssertEqual(phases, [.began])
		bar.touchEnded(identity: first, x: 12, cancelled: true)
		XCTAssertEqual(phases, [.began, .cancelled])
	}

	func testDragEndStartsTheTail() {
		let widget = runningWidget()
		widget.barTouched(.began, x: x(forLevel: 12))
		widget.barTouched(.cancelled, x: x(forLevel: 12))
		XCTAssertTrue(widget.isRed)
		scheduler.advance(by: 999)
		XCTAssertTrue(widget.isRed)
		scheduler.advance(by: 1)
		XCTAssertFalse(widget.isRed)
		XCTAssertEqual(widget.barView.filledColor, Palette.lavender)
	}

	// MARK: Look

	func testColoursPerState() {
		let widget = runningWidget()
		// Idle.
		XCTAssertEqual(widget.glyphColor, Palette.lavender)
		XCTAssertEqual(widget.barView.filledColor, Palette.lavender)
		XCTAssertEqual(widget.barView.emptyColor, Palette.hoodShade)
		XCTAssertEqual(widget.barView.filledCount, 8)
		// Changing.
		widget.barTouched(.began, x: x(forLevel: 10))
		XCTAssertEqual(widget.barView.filledColor, Palette.red)
		XCTAssertEqual(widget.glyphColor, Palette.lavender)
		XCTAssertEqual(widget.glyphRows, VolumeGlyphs.speaker(waves: 2))
		widget.barTouched(.ended, x: x(forLevel: 10))
		scheduler.advance(by: 1000)
		// Muted.
		source.send(volume: 0.625, muted: true)
		XCTAssertEqual(widget.glyphRows, NowPlayingGlyphs.mute)
		XCTAssertEqual(widget.glyphColor, Palette.faceShade)
		XCTAssertEqual(widget.barView.filledColor, Palette.hood)
		XCTAssertEqual(widget.barView.filledCount, 10, "the remembered level")
		// Not adjustable.
		source.send(OutputVolumeState(hasDevice: true, isMuted: false, canMute: true, volume: nil, canSetVolume: false, device: 10))
		XCTAssertEqual(widget.glyphRows, VolumeGlyphs.speaker(waves: 0))
		XCTAssertEqual(widget.glyphColor, Palette.hood)
		XCTAssertEqual(widget.barView.filledCount, 0)
		XCTAssertEqual(widget.barView.emptyColor, Palette.hoodShade)
	}

	func testUnsettableDeviceShowsDimEmptyBarAndIgnoresTouches() {
		source = FakeVolumeSource(volume: 0.5, canSetVolume: false)
		let widget = runningWidget()
		XCTAssertEqual(widget.view.fittingSize.width, 124, "the bar stays, so nothing jumps")
		XCTAssertNotNil(widget.barView.superview)
		XCTAssertEqual(widget.barView.filledCount, 0)
		widget.barTouched(.began, x: 100)
		widget.barTouched(.moved, x: 110)
		widget.barTouched(.ended, x: 110)
		XCTAssertEqual(source.calls, [])
		XCTAssertFalse(widget.isRed)
	}

	func testNoDeviceDoesNotTrap() {
		source = FakeVolumeSource(volume: nil, canMute: false, canSetVolume: false, hasDevice: false, device: nil)
		let widget = runningWidget()
		widget.glyphTapped()
		widget.barTouched(.began, x: 60)
		widget.barTouched(.ended, x: 60)
		XCTAssertEqual(source.calls, [])
		XCTAssertEqual(widget.glyphRows, VolumeGlyphs.speaker(waves: 0))
		XCTAssertEqual(widget.glyphColor, Palette.hood)
		XCTAssertEqual(widget.barView.filledCount, 0)
		XCTAssertFalse(widget.barView.accessibilityPerformIncrement())
	}

	// MARK: Red only while changing

	func testDeviceSwitchRedrawsWithoutRed() {
		let widget = runningWidget()
		source.send(volume: 0.8, device: 20)
		XCTAssertEqual(widget.shownLevel, 13)
		XCTAssertFalse(widget.isRed)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	func testMuteToggleIsNotRed() {
		let widget = runningWidget()
		source.send(muted: true)
		XCTAssertFalse(widget.isRed)
		source.send(muted: false)
		XCTAssertFalse(widget.isRed)
	}

	func testOutsideChangeIsRed() {
		source = FakeVolumeSource(volume: 0.3)
		let widget = runningWidget()
		XCTAssertFalse(widget.isRed)
		source.send(volume: 0.6)
		XCTAssertTrue(widget.isRed)
		XCTAssertEqual(widget.shownLevel, 10)
		scheduler.advance(by: 1000)
		XCTAssertFalse(widget.isRed)
	}

	func testTinyDifferenceIsNotAChange() {
		source = FakeVolumeSource(volume: 0.3)
		let widget = runningWidget()
		source.send(volume: 0.3005)
		XCTAssertFalse(widget.isRed)
	}

	// MARK: Width

	func testWidthFollowsStyle() {
		let widget = makeWidget()
		XCTAssertEqual(widget.style, .wide)
		XCTAssertEqual(widget.view.fittingSize, NSSize(width: 124, height: 30))
		XCTAssertEqual(widget.barView.barWidth, 94)
		XCTAssertTrue(widget.barView.isDescendant(of: widget.view))

		budget = (.withControlStrip, 681)
		widget.budgetDidChange()
		XCTAssertEqual(widget.style, .narrow)
		XCTAssertEqual(widget.view.fittingSize, NSSize(width: 92, height: 30))
		XCTAssertEqual(widget.barView.barWidth, 62)

		budget = (.withControlStrip, 717)
		widget.budgetDidChange()
		XCTAssertEqual(widget.style, .glyphOnly)
		XCTAssertEqual(widget.view.fittingSize, NSSize(width: 22, height: 30))
		XCTAssertFalse(widget.barView.isDescendant(of: widget.view), "no bar view in the tree")
	}

	func testResizesLiveOnBudgetChange() {
		let widget = runningWidget()
		XCTAssertEqual(widget.view.fittingSize.width, 124)
		budget = (.withControlStrip, 717)
		center.post(name: .shouldReloadRow, object: nil)
		XCTAssertEqual(widget.view.fittingSize.width, 22)
		budget = (.withControlStrip, 681)
		center.post(name: .launcherAppsDidChange, object: nil)
		XCTAssertEqual(widget.view.fittingSize.width, 92)
		budget = (.fullWidth, 861)
		center.post(name: .spotifyCoversDidChange, object: nil)
		XCTAssertEqual(widget.view.fittingSize.width, 124)
		XCTAssertTrue(widget.isRunning, "the same widget, still running")
	}

	/// Customize changed the items on the row.
	func testResizesWhenTheRowItemsChange() {
		let widget = runningWidget()
		XCTAssertEqual(widget.view.fittingSize.width, 124)
		budget = (.withControlStrip, 681)
		center.post(name: .rowItemsDidChange, object: nil)
		XCTAssertEqual(widget.view.fittingSize.width, 92)
	}

	/// The app's budget counts only the items on the saved row.
	/// Runs on any Mac: the battery reading is injected, so a runner without a battery
	/// (CI) and a MacBook get the same answer.
	func testCurrentBudgetCountsOnlyTheSavedRow() {
		for hasBattery in [true, false] {
			let store = makeIsolatedDefaults(for: self)
			Preferences[.layoutStyle] = LayoutStyle.withControlStrip.rawValue
			let budget = VolumeWidget.makeBudget(hasBattery: { hasBattery })
			let full = budget()
			XCTAssertEqual(full.layout, .withControlStrip)
			XCTAssertEqual(full.widthWithoutVolume,
						   RowBudget.widthWithoutVolume(layout: .withControlStrip, launcherApps: 0, coversOn: false,
														disabled: [], hasBattery: { hasBattery }), "battery \(hasBattery)")
			let withoutBuddy = BuiltInWidgets.defaultRow.map(\.rawValue).filter { $0 != BuiltInWidgets.buddyIdentifier }
			store.set(["CurrentItems": withoutBuddy], forKey: RowBudget.savedRowKey)
			XCTAssertEqual(budget().widthWithoutVolume, full.widthWithoutVolume - RowBudget.buddyWidth - RowBudget.itemGap,
						   "battery \(hasBattery)")
		}
	}

	/// A Mac without a battery leaves out the Battery and its gap; with one, the room shrinks.
	func testBudgetLeavesOutTheBatteryOnAMacWithoutOne() {
		_ = makeIsolatedDefaults(for: self)
		Preferences[.layoutStyle] = LayoutStyle.withControlStrip.rawValue
		let without = VolumeWidget.makeBudget(hasBattery: { false })().widthWithoutVolume
		let with = VolumeWidget.makeBudget(hasBattery: { true })().widthWithoutVolume
		let others = RowBudget.widthWithoutVolumeAndBattery(layout: .withControlStrip, launcherApps: 0, coversOn: false,
															disabled: [])
		XCTAssertEqual(without, others)
		XCTAssertEqual(with, others + RowBudget.itemGap
					   + RowBudget.batteryWidth(layout: .withControlStrip, widthWithoutBattery: others))
	}

	/// The app's budget reads this Mac's battery: it matches the injected one with the same reading.
	func testCurrentBudgetReadsThisMacsBattery() {
		_ = makeIsolatedDefaults(for: self)
		Preferences[.layoutStyle] = LayoutStyle.withControlStrip.rawValue
		let hasBattery = BatterySource.shared.read().hasBattery
		XCTAssertEqual(VolumeWidget.currentBudget().widthWithoutVolume,
					   VolumeWidget.makeBudget(hasBattery: { hasBattery })().widthWithoutVolume)
	}

	func testGlyphOnlyStillMutes() {
		budget = (.withControlStrip, 773)
		let widget = runningWidget()
		XCTAssertEqual(widget.style, .glyphOnly)
		widget.glyphTapped()
		XCTAssertEqual(source.calls, [.setMuted(true)])
		XCTAssertEqual(widget.view.accessibilityValue() as? String, "50%")
	}

	// MARK: Accessibility

	func testAccessibility() {
		let widget = runningWidget()
		XCTAssertEqual(widget.customizationLabel, "Volume")
		XCTAssertEqual(widget.barView.accessibilityRole(), .slider)
		XCTAssertEqual(widget.barView.accessibilityLabel(), "Volume")
		XCTAssertEqual(widget.barView.accessibilityValue() as? String, "50%")
		XCTAssertEqual(widget.glyphButton.accessibilityLabel(), "Mute")
		source.send(muted: true)
		XCTAssertEqual(widget.glyphButton.accessibilityLabel(), "Unmute")
		source.send(OutputVolumeState(hasDevice: true, isMuted: false, canMute: false, volume: nil, canSetVolume: false, device: 10))
		XCTAssertEqual(widget.glyphButton.accessibilityLabel(), "Mute not available")
		XCTAssertEqual(widget.barView.accessibilityValue() as? String, "Not adjustable")
	}

	func testAccessibilityIncrementSteps() {
		let widget = runningWidget()
		XCTAssertTrue(widget.barView.accessibilityPerformIncrement())
		XCTAssertEqual(source.calls, [.setVolume(0.5625)])
		XCTAssertTrue(widget.barView.accessibilityPerformDecrement())
		XCTAssertEqual(source.calls.last, .setVolume(0.5))
		source.send(OutputVolumeState(hasDevice: true, isMuted: false, canMute: true, volume: 0.5, canSetVolume: false, device: 10))
		XCTAssertFalse(widget.barView.accessibilityPerformIncrement())
		XCTAssertFalse(widget.barView.accessibilityPerformDecrement())
	}

	// MARK: Registry

	func testRegistered() throws {
		let info = try XCTUnwrap(BuiltInWidgets.all.first { $0.bundleIdentifier == BuiltInWidgets.volumeIdentifier })
		XCTAssertEqual(BuiltInWidgets.volumeIdentifier, "com.garycharbel.touchbar-customizations.volume")
		XCTAssertEqual(info.name, "Volume")
		XCTAssertEqual(info.visibilityPriority, .normal)
		XCTAssertTrue(info.principalClass is VolumeWidget.Type)
		XCTAssertFalse(info.hasPreferences)
	}

}
