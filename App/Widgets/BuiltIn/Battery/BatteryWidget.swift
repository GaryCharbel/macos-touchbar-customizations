//
//  BatteryWidget.swift
//  Touchbar Customizations
//
//  The battery on the row. Listens for power changes only while the row is visible and
//  the widget is in a window; blinks (a 1 s phase through the shared scheduler) only
//  while critical, active and motion is allowed. Nothing starts in `init()`.
//

import AppKit
import Combine
import PockKit

final class BatteryContainerView: NSView {

	var windowDidChange: (() -> Void)?

	override func viewDidMoveToWindow() {
		super.viewDidMoveToWindow()
		windowDidChange?()
	}
}

final class BatteryWidget: NSObject, PKWidget {

	static let identifier: String = BuiltInWidgets.batteryIdentifier
	static let height: CGFloat = 30
	/// One phase of the critical blink.
	static let blinkPhaseMs = 1000

	var customizationLabel: String = "Battery"
	var view: NSView!

	private(set) var state = BatteryState.none
	private(set) var look = BatteryLook.make(.none, reduceMotion: true)
	private(set) var blinkOn = true
	/// True between subscribing to the source and cancelling.
	private(set) var isObserving = false
	var isBlinking: Bool { blinkTask != nil }
	/// 0 once a read says there is no battery; before the first read the widget assumes one.
	private(set) var width: CGFloat = 0

	private let source: BatteryReading
	private let activity: RowActivity
	private let scheduler: BuddyScheduling
	/// Whether the row has room for the percentage (see `RowBudget.batteryShowsPercent`).
	private let showsPercent: () -> Bool
	private let reduceMotion: () -> Bool
	private let notificationCenter: NotificationCenter
	private let accessibilityCenter: NotificationCenter
	private let batteryView = BatteryView(frame: .zero)
	private var hasRead = false
	private var widthConstraint: NSLayoutConstraint!
	private var subscription: AnyCancellable?
	private var blinkTask: Cancellable?
	private var observers: [(NotificationCenter, NSObjectProtocol)] = []

	init(source: BatteryReading,
		 activity: RowActivity,
		 scheduler: BuddyScheduling,
		 showsPercent: @escaping () -> Bool,
		 reduceMotion: @escaping () -> Bool,
		 notificationCenter: NotificationCenter = .default,
		 accessibilityCenter: NotificationCenter = NSWorkspace.shared.notificationCenter) {
		self.source = source
		self.activity = activity
		self.scheduler = scheduler
		self.showsPercent = showsPercent
		self.reduceMotion = reduceMotion
		self.notificationCenter = notificationCenter
		self.accessibilityCenter = accessibilityCenter
		super.init()
		buildView()
		applyWidth()
		observe()
	}

	/// Nothing starts here: the loader creates every widget in the test host too, and
	/// Customize creates widgets that never reach the row.
	required convenience override init() {
		self.init(source: BatterySource.shared,
				  activity: .shared,
				  scheduler: TimerBuddyScheduler.makeDefault(),
				  showsPercent: { VolumeWidget.currentBatteryShowsPercent() },
				  reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion })
	}

	deinit {
		// The widget is released on the main thread (the row and Customize own it there), so
		// cancelling the source's run-loop subscription here is on main, as `observe` requires.
		subscription?.cancel()
		blinkTask?.cancel()
		for (center, token) in observers {
			center.removeObserver(token)
		}
	}

	// MARK: View

	private func buildView() {
		let container = BatteryContainerView(frame: NSRect(x: 0, y: 0, width: BatteryWidget.fullWidth(showsPercent()), height: BatteryWidget.height))
		container.windowDidChange = { [weak self] in
			self?.updateRunning()
		}
		container.translatesAutoresizingMaskIntoConstraints = false
		widthConstraint = container.widthAnchor.constraint(equalToConstant: container.frame.width)
		NSLayoutConstraint.activate([
			widthConstraint,
			container.heightAnchor.constraint(equalToConstant: BatteryWidget.height)
		])
		container.addSubview(batteryView)
		container.setAccessibilityElement(true)
		container.setAccessibilityRole(.group)
		container.setAccessibilityLabel(customizationLabel)
		view = container
		refresh()
	}

	private static func fullWidth(_ showsPercent: Bool) -> CGFloat {
		return RowBudget.batteryWidth(showsPercent: showsPercent)
	}

	private func applyWidth() {
		let next = (hasRead && !state.hasBattery) ? 0 : BatteryWidget.fullWidth(showsPercent())
		width = next
		widthConstraint.constant = next
		view.setFrameSize(NSSize(width: next, height: BatteryWidget.height))
		batteryView.frame = NSRect(x: 0, y: 0, width: next, height: BatteryWidget.height)
	}

	private func refresh() {
		look = BatteryLook.make(state, reduceMotion: reduceMotion())
		batteryView.update(state: state, look: look, showsPercent: showsPercent(), blinkOn: blinkOn)
		// Not exposed until a read says there is a battery (before it, the value would say "No battery").
		view.setAccessibilityElement(hasRead && state.hasBattery)
		view.setAccessibilityValue(BatteryLook.accessibilityValue(state))
	}

	// MARK: Running

	private func updateRunning() {
		if activity.isActive && view?.window != nil {
			start()
		} else {
			stop()
		}
	}

	private func start() {
		guard !isObserving else {
			return
		}
		isObserving = true
		subscription = source.observe { [weak self] next in
			self?.onMain { $0.receive(next) }
		}
		receive(source.read())
	}

	private func stop() {
		guard isObserving else {
			return
		}
		isObserving = false
		subscription?.cancel()
		subscription = nil
		stopBlinking()
		blinkOn = true
		refresh()
	}

	private func receive(_ next: BatteryState) {
		hasRead = true
		state = next
		applyWidth()
		refresh()
		updateBlinking()
	}

	// MARK: Blink

	private var shouldBlink: Bool {
		return isObserving && look.blinks
	}

	private func updateBlinking() {
		if shouldBlink {
			if blinkTask == nil {
				scheduleBlink()
			}
		} else {
			stopBlinking()
			if !blinkOn {
				blinkOn = true
				refresh()
			}
		}
	}

	private func scheduleBlink() {
		blinkTask = scheduler.after(BatteryWidget.blinkPhaseMs) { [weak self] in
			guard let self else {
				return
			}
			self.blinkTask = nil
			guard self.shouldBlink else {
				return
			}
			self.blinkOn.toggle()
			self.refresh()
			self.scheduleBlink()
		}
	}

	private func stopBlinking() {
		blinkTask?.cancel()
		blinkTask = nil
	}

	// MARK: Notifications

	private func observe() {
		observers.append((activity.notificationCenter, activity.notificationCenter.addObserver(
			forName: .rowActivityDidChange, object: activity, queue: nil) { [weak self] _ in
			self?.onMain { $0.updateRunning() }
		}))
		// The same signals as Volume's budget: the room for the percentage depends on them.
		for name in [NSNotification.Name.shouldReloadRow, .launcherAppsDidChange, .spotifyCoversDidChange,
					 .rowItemsDidChange, .discordVoiceStatusDidChange] {
			observers.append((notificationCenter, notificationCenter.addObserver(
				forName: name, object: nil, queue: nil) { [weak self] _ in
				self?.onMain { $0.layoutDidChange() }
			}))
		}
		observers.append((accessibilityCenter, accessibilityCenter.addObserver(
			forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
			self?.onMain { $0.motionDidChange() }
		}))
	}

	private func layoutDidChange() {
		applyWidth()
		refresh()
	}

	/// Reduce Motion on stops the blink at once and keeps the red steady.
	private func motionDidChange() {
		refresh()
		updateBlinking()
	}

	/// Notifications may arrive on any thread; the views and the timer live on main.
	private func onMain(_ block: @escaping (BatteryWidget) -> Void) {
		if Thread.isMainThread {
			block(self)
		} else {
			DispatchQueue.main.async { [weak self] in
				if let self {
					block(self)
				}
			}
		}
	}
}
