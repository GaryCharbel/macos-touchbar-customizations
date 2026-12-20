//
//  BuddyWidget.swift
//  Touchbar Customizations
//
//  The mascot on the Touch Bar: a 60 x 30 pt sprite, 2 pt per pixel, whose mood
//  follows the inputs (away, muted, playing) and hops once on a track change or
//  an app opened from the Launcher. Nothing runs while the row is inactive or the
//  buddy is not on it (in a window).
//

import AppKit
import Combine
import PockKit

final class BuddyWidget: NSObject, PKWidget {

	static let identifier: String = BuiltInWidgets.buddyIdentifier
	static let size = NSSize(width: 60, height: 30)
	static let pointsPerPixel = 2

	var customizationLabel: String = "Buddy"
	var view: NSView!

	let imageView = PixelImageView(frame: NSRect(origin: .zero, size: BuddyWidget.size))
	let art: BuddyArt?
	/// Nil only when the art is missing; the widget then shows nothing.
	let animator: BuddyAnimator?
	private(set) var inputs = BuddyInputs(isAway: false, isMuted: false, isPlaying: false) {
		didSet {
			if inputs != oldValue {
				animator?.setBase(BuddyMoodResolver.baseMood(inputs))
			}
		}
	}
	/// True between starting and stopping the sources and the animator.
	private(set) var isRunning = false

	private let activity: RowActivity
	private let muteSource: OutputMuting
	private let awaySource: BuddyAwaySensing
	/// The mute subscription, held only while running.
	private var muteSubscription: AnyCancellable?
	private let reduceMotion: () -> Bool
	private let notificationCenter: NotificationCenter
	private let workspaceCenter: NotificationCenter
	private var observers: [NSObjectProtocol] = []
	private var workspaceObserver: NSObjectProtocol?
	private var activityObserver: NSObjectProtocol?

	init(activity: RowActivity,
		 art: BuddyArt?,
		 scheduler: BuddyScheduling,
		 muteSource: OutputMuting,
		 awaySource: BuddyAwaySensing,
		 reduceMotion: @escaping () -> Bool,
		 notificationCenter: NotificationCenter = .default,
		 workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter) {
		self.activity = activity
		self.art = art
		self.animator = art.map { BuddyAnimator(sheet: $0.sheet, scheduler: scheduler, reduceMotion: reduceMotion()) }
		self.muteSource = muteSource
		self.awaySource = awaySource
		self.reduceMotion = reduceMotion
		self.notificationCenter = notificationCenter
		self.workspaceCenter = workspaceCenter
		super.init()
		buildView()
		// Draw once whatever the state, so a cached row never shows an empty buddy.
		show(.idle, 0)
		animator?.onFrame = { [weak self] mood, frame in
			self?.show(mood, frame)
		}
		observe()
		updateRunning()
	}

	/// Nothing starts here: the sources and the animator run only while the row is active
	/// and the buddy is on it.
	required convenience override init() {
		let scheduler = TimerBuddyScheduler.makeDefault()
		self.init(activity: .shared,
				  art: BuddyArt.shared,
				  scheduler: scheduler,
				  muteSource: OutputVolumeSource.default,
				  awaySource: BuddyAwaySource.makeDefault(scheduler: scheduler),
				  reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion })
	}

	deinit {
		stop()
		observers.forEach { notificationCenter.removeObserver($0) }
		if let workspaceObserver {
			workspaceCenter.removeObserver(workspaceObserver)
		}
		if let activityObserver {
			activity.notificationCenter.removeObserver(activityObserver)
		}
	}

	// MARK: View

	private func buildView() {
		let container = WindowReportingView(frame: NSRect(origin: .zero, size: BuddyWidget.size))
		container.windowDidChange = { [weak self] in
			self?.updateRunning()
		}
		container.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			container.widthAnchor.constraint(equalToConstant: BuddyWidget.size.width),
			container.heightAnchor.constraint(equalToConstant: BuddyWidget.size.height)
		])
		imageView.pointsPerPixel = BuddyWidget.pointsPerPixel
		container.addSubview(imageView)
		container.setAccessibilityElement(true)
		container.setAccessibilityRole(.image)
		view = container
	}

	private func show(_ mood: BuddyMood, _ frame: Int) {
		imageView.image = art?.image(mood, frame)
		view.setAccessibilityLabel("\(customizationLabel), \(mood.spokenName)")
	}

	// MARK: Running

	/// Runs only while the row is active and the buddy's view is on it (in a window).
	private func updateRunning() {
		if activity.isActive && view?.window != nil {
			start()
		} else {
			stop()
		}
	}

	private func start() {
		guard !isRunning, let animator else {
			return
		}
		isRunning = true
		muteSubscription = muteSource.observe { [weak self] muted in
			self?.onMain { $0.inputs.isMuted = muted }
		}
		awaySource.start()
		inputs.isMuted = muteSource.isMuted
		inputs.isAway = awaySource.isAway
		animator.setReduceMotion(reduceMotion())
		animator.resume()
	}

	private func stop() {
		guard isRunning else {
			return
		}
		isRunning = false
		muteSubscription?.cancel()
		muteSubscription = nil
		awaySource.stop()
		animator?.pause()
	}

	// MARK: Observers

	private func observe() {
		activityObserver = activity.notificationCenter.addObserver(
			forName: .rowActivityDidChange, object: activity, queue: nil) { [weak self] _ in
			self?.onMain { $0.updateRunning() }
		}
		awaySource.onChange = { [weak self] away in
			self?.onMain { $0.inputs.isAway = away }
		}
		observers.append(notificationCenter.addObserver(
			forName: .nowPlayingStateDidChange, object: nil, queue: nil) { [weak self] note in
			guard let playing = note.userInfo?["isPlaying"] as? Bool else {
				return
			}
			self?.onMain { $0.inputs.isPlaying = playing }
		})
		observers.append(notificationCenter.addObserver(
			forName: .nowPlayingTrackDidChange, object: nil, queue: nil) { [weak self] _ in
			self?.onMain { $0.animator?.trackDidChange() }
		})
		observers.append(notificationCenter.addObserver(
			forName: .launcherDidOpenApp, object: nil, queue: nil) { [weak self] _ in
			self?.onMain { $0.animator?.celebrate() }
		})
		workspaceObserver = workspaceCenter.addObserver(
			forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
			self?.onMain { $0.animator?.setReduceMotion($0.reduceMotion()) }
		}
	}

	/// Notifications may arrive on any thread; the view and the timers live on main.
	private func onMain(_ block: @escaping (BuddyWidget) -> Void) {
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
