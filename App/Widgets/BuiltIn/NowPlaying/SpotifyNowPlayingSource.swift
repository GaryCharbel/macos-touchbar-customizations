//
//  SpotifyNowPlayingSource.swift
//  Touchbar Customizations
//
//  What Spotify plays, kept up to date by events, not polling: Spotify's own
//  playback notification, Spotify launching or quitting, and the row becoming
//  visible. Reads run on a serial queue; results arrive on main. Between reads the
//  position is extrapolated locally.
//

import AppKit
import Combine

/// What the Now Playing widget needs from a source. Main thread only.
protocol NowPlayingSourcing: AnyObject {
	var state: NowPlayingState { get }
	/// The playback position at `date`, extrapolated from the last read while playing.
	func position(at date: Date) -> TimeInterval
	/// Calls `handler` on main with each new state until the token is cancelled. The first
	/// observer starts the source, the last one stops it.
	func observe(_ handler: @escaping (NowPlayingState) -> Void) -> AnyCancellable
	func send(_ command: SpotifyCommand)
	/// Reads Spotify's state again now (the lyrics view re-syncs its position with this).
	func refreshNow()
}

final class SpotifyNowPlayingSource: NowPlayingSourcing {

	/// Spotify posts this (distributed) on play, pause, skip and, reportedly, seek.
	static let playbackNotification = Notification.Name("com.spotify.client.PlaybackStateChanged")

	/// The app's source. Under XCTest its Spotify is inert and its system notification
	/// centres are private ones, so it can never reach Spotify or the system.
	static let shared: SpotifyNowPlayingSource = {
		let tests = AppDelegate.isRunningTests
		return SpotifyNowPlayingSource(
			scripting: SpotifyAppleEvents.makeDefault(),
			queue: DispatchQueue(label: "com.garycharbel.touchbar-customizations.spotify", qos: .utility),
			distributedCenter: tests ? NotificationCenter() : DistributedNotificationCenter.default(),
			workspaceCenter: tests ? NotificationCenter() : NSWorkspace.shared.notificationCenter)
	}()

	/// Observers this process has on the real distributed notification centre (main only).
	private(set) static var liveDistributedObserverCount = 0

	static func isSpotify(bundleIdentifier: String?) -> Bool {
		return bundleIdentifier == SpotifyAppleEvents.bundleIdentifier
	}

	let scripting: SpotifyScripting
	private(set) var state: NowPlayingState = .unavailable
	/// When the current state was read.
	private(set) var readAt: Date
	private(set) var isStarted = false

	/// Observers on the distributed and workspace centres; installed only while started
	/// and the row is active.
	var systemObserverCount: Int { distributedObservers.count + workspaceObservers.count }

	private let queue: DispatchQueue
	private let activity: RowActivity
	private let notificationCenter: NotificationCenter
	private let distributedCenter: NotificationCenter
	private let workspaceCenter: NotificationCenter
	private let now: () -> Date
	private let uptime: () -> TimeInterval
	private var detector = TrackChangeDetector()
	private var handlers: [Int: (NowPlayingState) -> Void] = [:]
	private var nextHandlerID = 0
	private var activityObserver: NSObjectProtocol?
	private var distributedObservers: [NSObjectProtocol] = []
	private var workspaceObservers: [NSObjectProtocol] = []
	/// Bumped by `stop()`, so reads already on the queue are dropped.
	private var generation = 0
	/// The generation of the read waiting on the queue, if any. Touched only on the queue.
	/// A read pending for an older generation (before a stop and start) will be dropped,
	/// so it is not shared with a refresh of the new one.
	private var pendingGeneration: Int?

	init(scripting: SpotifyScripting,
		 queue: DispatchQueue,
		 activity: RowActivity = .shared,
		 notificationCenter: NotificationCenter = .default,
		 distributedCenter: NotificationCenter = DistributedNotificationCenter.default(),
		 workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
		 now: @escaping () -> Date = { Date() },
		 uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
		self.scripting = scripting
		self.queue = queue
		self.activity = activity
		self.notificationCenter = notificationCenter
		self.distributedCenter = distributedCenter
		self.workspaceCenter = workspaceCenter
		self.now = now
		self.uptime = uptime
		self.readAt = now()
	}

	deinit {
		stop()
	}

	// MARK: Running

	/// Starts listening, and reads once if the row is active. Does nothing if started.
	func start() {
		guard !isStarted else {
			return
		}
		isStarted = true
		activityObserver = activity.notificationCenter.addObserver(
			forName: .rowActivityDidChange, object: activity, queue: nil) { [weak self] _ in
			self?.onMain { $0.activityDidChange() }
		}
		activityDidChange()
	}

	/// Removes every observer and drops reads in flight. The last state is kept.
	func stop() {
		guard isStarted else {
			return
		}
		isStarted = false
		generation += 1
		if let activityObserver {
			activity.notificationCenter.removeObserver(activityObserver)
		}
		activityObserver = nil
		removeSystemObservers()
	}

	func observe(_ handler: @escaping (NowPlayingState) -> Void) -> AnyCancellable {
		let id = nextHandlerID
		nextHandlerID += 1
		handlers[id] = handler
		start()
		return AnyCancellable { [weak self] in
			self?.onMain { $0.cancel(id) }
		}
	}

	private func cancel(_ id: Int) {
		guard handlers.removeValue(forKey: id) != nil, handlers.isEmpty else {
			return
		}
		stop()
	}

	/// Sends `command` to a running Spotify, then reads the result.
	func send(_ command: SpotifyCommand) {
		guard isStarted, activity.isActive else {
			return
		}
		let scripting = self.scripting
		enqueue {
			guard scripting.isRunning() else {
				return .unavailable
			}
			do {
				try scripting.send(command)
				return try scripting.readState()
			} catch {
				return SpotifyAppleEvents.resolve(error)
			}
		}
	}

	func position(at date: Date) -> TimeInterval {
		switch state {
		case .playing(let track):
			return SpotifyNowPlayingSource.clamp(track.position + date.timeIntervalSince(readAt), track.duration)
		case .paused(let track):
			return SpotifyNowPlayingSource.clamp(track.position, track.duration)
		case .unavailable, .notPermitted, .stopped:
			return 0
		}
	}

	private static func clamp(_ position: TimeInterval, _ duration: TimeInterval) -> TimeInterval {
		guard position.isFinite, duration.isFinite, duration > 0 else {
			return 0
		}
		return min(max(0, position), duration)
	}

	/// Test hook: waits until the queue has run everything sent to it so far.
	func waitForQueue() {
		queue.sync {}
	}

	// MARK: Events

	private func activityDidChange() {
		guard isStarted else {
			return
		}
		if activity.isActive {
			addSystemObservers()
			refresh()
		} else {
			removeSystemObservers()
		}
	}

	func refreshNow() {
		refresh()
	}

	/// Spotify launched or quit (also called by tests).
	func spotifyDidLaunchOrQuit() {
		refresh()
	}

	private func addSystemObservers() {
		guard distributedObservers.isEmpty, workspaceObservers.isEmpty else {
			return
		}
		distributedObservers.append(distributedCenter.addObserver(
			forName: SpotifyNowPlayingSource.playbackNotification, object: nil, queue: nil) { [weak self] _ in
			self?.onMain { $0.refresh() }
		})
		if distributedCenter is DistributedNotificationCenter {
			SpotifyNowPlayingSource.liveDistributedObserverCount += distributedObservers.count
		}
		let appEvents: [Notification.Name] = [NSWorkspace.didLaunchApplicationNotification,
											  NSWorkspace.didTerminateApplicationNotification]
		workspaceObservers = appEvents.map { name in
			workspaceCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
				let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
				guard SpotifyNowPlayingSource.isSpotify(bundleIdentifier: app?.bundleIdentifier) else {
					return
				}
				self?.onMain { $0.spotifyDidLaunchOrQuit() }
			}
		}
	}

	private func removeSystemObservers() {
		if distributedCenter is DistributedNotificationCenter {
			SpotifyNowPlayingSource.liveDistributedObserverCount -= distributedObservers.count
		}
		distributedObservers.forEach { distributedCenter.removeObserver($0) }
		distributedObservers = []
		workspaceObservers.forEach { workspaceCenter.removeObserver($0) }
		workspaceObservers = []
	}

	// MARK: Reading

	/// One read on the queue; never reads a Spotify that isn't running. Refreshes asked
	/// for while a read of the same generation is still waiting on the queue share that read.
	private func refresh() {
		guard isStarted, activity.isActive else {
			return
		}
		let scripting = self.scripting
		let generation = self.generation
		queue.async { [weak self] in
			guard let self, self.pendingGeneration != generation else {
				return
			}
			self.pendingGeneration = generation
			self.queue.async { [weak self] in
				guard let self else {
					return
				}
				// Cleared before reading: a change during the read gets a read of its own.
				// A newer generation's pending read is left alone.
				if self.pendingGeneration == generation {
					self.pendingGeneration = nil
				}
				let result: NowPlayingState?
				if !scripting.isRunning() {
					result = .unavailable
				} else {
					do {
						result = try scripting.readState()
					} catch {
						result = SpotifyAppleEvents.resolve(error)
					}
				}
				DispatchQueue.main.async { [weak self] in
					self?.apply(result, generation: generation)
				}
			}
		}
	}

	/// Runs `work` on the queue and applies its result on main. Nil keeps the state.
	private func enqueue(_ work: @escaping () -> NowPlayingState?) {
		let generation = self.generation
		queue.async { [weak self] in
			let result = work()
			DispatchQueue.main.async {
				self?.apply(result, generation: generation)
			}
		}
	}

	private func apply(_ result: NowPlayingState?, generation: Int) {
		guard generation == self.generation, isStarted, let result else {
			return
		}
		let previous = state
		state = result
		readAt = now()
		guard result != previous else {
			return
		}
		// Position-only changes (a seek, a re-read) are not news for anyone but the widget.
		if !SpotifyNowPlayingSource.samePlayback(result, previous) {
			// The state first: the buddy hops on a track change only while music is its mood.
			notificationCenter.post(name: .nowPlayingStateDidChange, object: self,
									userInfo: ["isPlaying": result.isPlaying, "state": result])
			if detector.observe(result.track, at: uptime()), let track = result.track {
				notificationCenter.post(name: .nowPlayingTrackDidChange, object: track)
			}
		}
		for id in handlers.keys.sorted() {
			handlers[id]?(result)
		}
	}

	/// Same kind of state and the same track, ignoring the position.
	static func samePlayback(_ a: NowPlayingState, _ b: NowPlayingState) -> Bool {
		switch (a, b) {
		case (.playing(let x), .playing(let y)), (.paused(let x), .paused(let y)):
			return x.id == y.id && x.title == y.title && x.artist == y.artist && x.album == y.album
				&& x.artworkURL == y.artworkURL && x.duration == y.duration
		default:
			return a == b
		}
	}

	/// System notifications may arrive on any thread; state lives on main.
	private func onMain(_ block: @escaping (SpotifyNowPlayingSource) -> Void) {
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
