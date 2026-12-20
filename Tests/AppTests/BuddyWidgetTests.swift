//
//  BuddyWidgetTests.swift
//  AppTests
//
//  The widget gets its own RowActivity, notification centres, scheduler and
//  sources, so nothing ticks on real time or reaches the audio system.
//

import Combine
import XCTest
import PockKit
@testable import TouchbarCustomizations

/// Counts subscriptions and lets a test flip the mute state.
private final class FakeMuteSource: OutputMuting {
	var isMuted = false
	private var handlers: [Int: (Bool) -> Void] = [:]
	private var nextID = 0
	private(set) var subscribeCount = 0
	private(set) var cancelCount = 0

	var observerCount: Int { handlers.count }

	func observe(_ handler: @escaping (Bool) -> Void) -> AnyCancellable {
		let id = nextID
		nextID += 1
		subscribeCount += 1
		handlers[id] = handler
		return AnyCancellable { [weak self] in
			guard let self, self.handlers.removeValue(forKey: id) != nil else {
				return
			}
			self.cancelCount += 1
		}
	}

	func set(_ muted: Bool) {
		isMuted = muted
		handlers.values.forEach { $0(muted) }
	}
}

final class BuddyWidgetTests: XCTestCase {

	private var center: NotificationCenter!
	private var workspaceCenter: NotificationCenter!
	private var activity: RowActivity!
	private var scheduler: FakeBuddyScheduler!
	private var mute: FakeMuteSource!
	private var idleSeconds: TimeInterval = 0
	private var reduceMotion = false

	override func setUp() {
		super.setUp()
		_ = makeIsolatedDefaults(for: self)
		center = NotificationCenter()
		workspaceCenter = NotificationCenter()
		activity = RowActivity(notificationCenter: NotificationCenter())
		scheduler = FakeBuddyScheduler()
		mute = FakeMuteSource()
		idleSeconds = 0
		reduceMotion = false
	}

	/// Off-screen windows standing in for the Touch Bar's; never ordered front.
	private var windows: [NSWindow] = []

	override func tearDown() {
		windows.forEach { $0.contentView?.subviews.forEach { $0.removeFromSuperview() } }
		windows = []
		super.tearDown()
	}

	/// Puts the widget's view in a window, as the row does when it shows the item.
	private func putOnScreen(_ widget: BuddyWidget) {
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 30), styleMask: [.borderless],
							  backing: .buffered, defer: true)
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(widget.view)
		windows.append(window)
	}

	/// On the row (in a window) unless a test says otherwise.
	private func makeWidget(onScreen: Bool = true) throws -> BuddyWidget {
		let art = try BuddyArt.load(from: Bundle(for: BuddyWidget.self))
		let away = BuddyAwaySource(scheduler: scheduler, idleSeconds: { [unowned self] in self.idleSeconds })
		let widget = BuddyWidget(activity: activity,
								 art: art,
								 scheduler: scheduler,
								 muteSource: mute,
								 awaySource: away,
								 reduceMotion: { [unowned self] in self.reduceMotion },
								 notificationCenter: center,
								 workspaceCenter: workspaceCenter)
		if onScreen {
			putOnScreen(widget)
		}
		return widget
	}

	private func setActive(_ active: Bool) {
		activity.update(rowVisible: active, locked: false, screensAsleep: false, touchBarAvailable: true)
	}

	func testLabelledBuddy() throws {
		let widget = try makeWidget()
		XCTAssertEqual(widget.customizationLabel, "Buddy")
		XCTAssertEqual(BuddyWidget.identifier, BuiltInWidgets.buddyIdentifier)
		XCTAssertEqual(widget.view.accessibilityLabel(), "Buddy, idle")
	}

	func testRegisteredWithLowPriority() throws {
		let info = try XCTUnwrap(BuiltInWidgets.all.first { $0.bundleIdentifier == BuiltInWidgets.buddyIdentifier })
		XCTAssertEqual(info.name, "Buddy")
		XCTAssertEqual(info.visibilityPriority, .low)
		XCTAssertTrue(info.principalClass === BuddyWidget.self)
		XCTAssertEqual(BuiltInWidgets.buddyIdentifier, "com.garycharbel.touchbar-customizations.buddy")
	}

	/// 60 x 30 pt at a whole-point origin, 2 pt per sprite pixel.
	func testFixedSizeView() throws {
		let widget = try makeWidget()
		let view = try XCTUnwrap(widget.view)
		XCTAssertFalse(view.translatesAutoresizingMaskIntoConstraints)
		view.layoutSubtreeIfNeeded()
		XCTAssertEqual(view.fittingSize, NSSize(width: 60, height: 30))
		XCTAssertEqual(widget.imageView.frame, NSRect(x: 0, y: 0, width: 60, height: 30))
		XCTAssertEqual(widget.imageView.pointsPerPixel, 2)
		XCTAssertEqual(widget.imageView.intrinsicContentSize, NSSize(width: 60, height: 30))
	}

	/// A cached row never shows an empty buddy: idle frame 0 is drawn at once.
	func testDrawsOnCreationWhileInactive() throws {
		let widget = try makeWidget()
		XCTAssertNotNil(widget.imageView.image)
		XCTAssertTrue(widget.imageView.image === widget.art?.image(.idle, 0))
	}

	func testNothingStartsAtInit() throws {
		let widget = try makeWidget()
		XCTAssertEqual(mute.subscribeCount, 0, "no mute listener")
		XCTAssertEqual(scheduler.pendingCount, 0, "no away poll, no animation timer")
		XCTAssertTrue(widget.animator?.isPaused ?? false)

		setActive(true)
		XCTAssertEqual(mute.observerCount, 1)
		XCTAssertFalse(widget.animator?.isPaused ?? true)
		XCTAssertTrue(scheduler.pendingDelays.contains(30_000), "the away poll runs")
		XCTAssertTrue(scheduler.pendingDelays.contains(1200), "the idle loop runs")

		setActive(false)
		XCTAssertEqual(mute.observerCount, 0, "the subscription is cancelled")
		XCTAssertTrue(widget.animator?.isPaused ?? false)
		XCTAssertEqual(scheduler.pendingCount, 0, "everything stops while the row is inactive")
	}

	func testStartsAtInitWhenTheRowIsAlreadyActive() throws {
		setActive(true)
		let widget = try makeWidget()
		XCTAssertEqual(mute.observerCount, 1)
		XCTAssertFalse(widget.animator?.isPaused ?? true)
	}

	/// Customize creates (and the row caches) every allowed widget: one that is not on
	/// the row, or was removed from it, never runs, even while the row is active.
	func testRunsOnlyWhileActiveAndInAWindow() throws {
		setActive(true)
		let widget = try makeWidget(onScreen: false)
		XCTAssertFalse(widget.isRunning, "active but not in a window")
		XCTAssertEqual(mute.observerCount, 0)
		XCTAssertEqual(scheduler.pendingCount, 0)
		putOnScreen(widget)
		XCTAssertTrue(widget.isRunning, "in a window and active: runs")
		XCTAssertEqual(mute.observerCount, 1)
		XCTAssertFalse(widget.animator?.isPaused ?? true)
		setActive(false)
		XCTAssertFalse(widget.isRunning)
		setActive(true)
		XCTAssertTrue(widget.isRunning)
		widget.view.removeFromSuperview()
		XCTAssertFalse(widget.isRunning, "removed from the window: stops")
		XCTAssertEqual(mute.observerCount, 0)
		XCTAssertTrue(widget.animator?.isPaused ?? false)
		XCTAssertEqual(scheduler.pendingCount, 0, "no away poll, no animation timer")
	}

	func testPlayingNotificationDrivesMusicMood() throws {
		setActive(true)
		let widget = try makeWidget()
		center.post(name: .nowPlayingStateDidChange, object: nil, userInfo: ["isPlaying": true])
		XCTAssertTrue(widget.inputs.isPlaying)
		XCTAssertEqual(widget.animator?.base, .music)
		XCTAssertTrue(widget.imageView.image === widget.art?.image(.music, 3), "rest frame without a track change")
		XCTAssertEqual(widget.view.accessibilityLabel(), "Buddy, music")

		center.post(name: .nowPlayingTrackDidChange, object: nil)
		XCTAssertTrue(widget.imageView.image === widget.art?.image(.music, 0), "one hop")

		center.post(name: .nowPlayingStateDidChange, object: nil, userInfo: ["isPlaying": false])
		XCTAssertEqual(widget.animator?.base, .idle)
		XCTAssertEqual(widget.view.accessibilityLabel(), "Buddy, idle")
	}

	func testStateWithoutAFlagIsIgnored() throws {
		let widget = try makeWidget()
		center.post(name: .nowPlayingStateDidChange, object: nil, userInfo: ["isPlaying": true])
		center.post(name: .nowPlayingStateDidChange, object: nil, userInfo: nil)
		XCTAssertTrue(widget.inputs.isPlaying)
	}

	func testMuteDrivesMutedMood() throws {
		setActive(true)
		let widget = try makeWidget()
		mute.set(true)
		XCTAssertEqual(widget.animator?.base, .muted)
		XCTAssertTrue(widget.imageView.image === widget.art?.image(.muted, 0))
		XCTAssertEqual(widget.view.accessibilityLabel(), "Buddy, muted")
		mute.set(false)
		XCTAssertEqual(widget.animator?.base, .idle)
	}

	func testMutedAtStartIsRead() throws {
		mute.isMuted = true
		let widget = try makeWidget()
		setActive(true)
		XCTAssertEqual(widget.animator?.base, .muted)
	}

	func testAwaySleeps() throws {
		setActive(true)
		let widget = try makeWidget()
		idleSeconds = 301
		scheduler.advance(by: 30_000)
		XCTAssertTrue(widget.inputs.isAway)
		XCTAssertEqual(widget.animator?.base, .sleep)
		XCTAssertEqual(widget.view.accessibilityLabel(), "Buddy, sleep")
	}

	func testLauncherOpenCelebrates() throws {
		setActive(true)
		let widget = try makeWidget()
		center.post(name: .launcherDidOpenApp, object: "com.apple.Safari")
		XCTAssertEqual(widget.animator?.current?.mood, .happy)
		XCTAssertEqual(widget.view.accessibilityLabel(), "Buddy, happy")
		scheduler.advance(by: 760)
		XCTAssertEqual(widget.animator?.current?.mood, .idle)
	}

	func testBlinkIsLabelledIdle() throws {
		scheduler.randomValue = 4000
		setActive(true)
		let widget = try makeWidget()
		scheduler.advance(to: 4000)
		XCTAssertEqual(widget.animator?.current?.mood, .blink)
		XCTAssertEqual(widget.view.accessibilityLabel(), "Buddy, idle")
	}

	func testReduceMotionNotification() throws {
		setActive(true)
		let widget = try makeWidget()
		XCTAssertFalse(widget.animator?.reduceMotion ?? true)
		reduceMotion = true
		workspaceCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
		XCTAssertTrue(widget.animator?.reduceMotion ?? false)
		XCTAssertFalse(scheduler.pendingDelays.contains(1200), "no idle loop under Reduce Motion")
	}

	func testReduceMotionReadAtStart() throws {
		reduceMotion = true
		let widget = try makeWidget()
		setActive(true)
		XCTAssertTrue(widget.animator?.reduceMotion ?? false)
	}

	func testReleasedWithTheRow() throws {
		setActive(true)
		weak var weakWidget: BuddyWidget?
		try autoreleasepool {
			let widget = try makeWidget()
			weakWidget = widget
		}
		XCTAssertNil(weakWidget)
		XCTAssertEqual(mute.subscribeCount, 1)
		XCTAssertEqual(mute.observerCount, 0, "a started widget cancels its subscription")
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	/// Without its art the widget shows nothing and never traps.
	func testMissingArtIsSafe() {
		let widget = BuddyWidget(activity: activity, art: nil, scheduler: scheduler, muteSource: mute,
								 awaySource: BuddyAwaySource(scheduler: scheduler, idleSeconds: nil),
								 reduceMotion: { false }, notificationCenter: center, workspaceCenter: workspaceCenter)
		putOnScreen(widget)
		setActive(true)
		center.post(name: .launcherDidOpenApp, object: nil)
		XCTAssertNil(widget.imageView.image)
		XCTAssertNil(widget.animator)
	}

}
