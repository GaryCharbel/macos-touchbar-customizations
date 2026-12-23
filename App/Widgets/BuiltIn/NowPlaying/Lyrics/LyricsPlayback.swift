//
//  LyricsPlayback.swift
//  Touchbar Customizations
//
//  Keeps the lyrics in time with Spotify. No per-frame polling: one wake at the next
//  line's time, plus a re-read of Spotify every 2 s (Spotify doesn't reliably say when
//  the user seeks). Both run only between `start()` and `stop()`, that is while the
//  lyrics view is open. Main thread only.
//

import Combine
import Foundation

final class LyricsPlayback {

	/// How often Spotify's position is re-read while started.
	static let resyncMs = 2000
	/// A line wake this close to its time counts as on time.
	static let earlyWakeSlack: TimeInterval = 0.25

	private(set) var lyrics: Lyrics
	/// `TrackChangeDetector.identity(of:)` of the track these lyrics belong to.
	private(set) var trackIdentity: String
	private(set) var isStarted = false
	private(set) var isPaused = false
	/// True while a wake for the next line is scheduled.
	var hasPendingLineWake: Bool { lineWake != nil }

	private let source: NowPlayingSourcing
	private let scheduler: BuddyScheduling
	private let onLine: (Int?) -> Void
	private let onEnd: () -> Void
	private let now: () -> Date
	private var lineWake: Cancellable?
	private var resyncTick: Cancellable?
	/// The index last sent to `onLine`; `.none` before the first one.
	private var reported: Int??
	/// True after a track change whose lyrics aren't known yet: nothing is shown.
	private var isWaitingForLyrics = false

	init(lyrics: Lyrics,
		 trackIdentity: String,
		 source: NowPlayingSourcing,
		 scheduler: BuddyScheduling,
		 onLine: @escaping (Int?) -> Void,
		 onEnd: @escaping () -> Void,
		 now: @escaping () -> Date = { Date() }) {
		self.lyrics = lyrics
		self.trackIdentity = trackIdentity
		self.source = source
		self.scheduler = scheduler
		self.onLine = onLine
		self.onEnd = onEnd
		self.now = now
	}

	deinit {
		lineWake?.cancel()
		resyncTick?.cancel()
	}

	/// Shows the line for the current position and starts the wakes. Does nothing if started.
	func start() {
		guard !isStarted else {
			return
		}
		isStarted = true
		isPaused = !source.state.isPlaying
		scheduleResync()
		sync()
	}

	/// Cancels every wake. Nothing is reported after this.
	func stop() {
		isStarted = false
		lineWake?.cancel()
		lineWake = nil
		resyncTick?.cancel()
		resyncTick = nil
	}

	/// A new state from the source.
	/// - Parameter lyricsForNewTrack: read only when `state` holds another track:
	///   `.some(lyrics)` swaps to them, `.some(nil)` (the track has none) ends, and `nil`
	///   (not known yet) shows no line until this is called again with an answer.
	func handle(_ state: NowPlayingState, lyricsForNewTrack: Lyrics??) {
		guard isStarted else {
			return
		}
		guard let track = state.track else {
			// Stopped, Spotify gone, or not allowed.
			end()
			return
		}
		let identity = TrackChangeDetector.identity(of: track)
		if identity != trackIdentity {
			switch lyricsForNewTrack {
			case .some(.none):
				end()
				return
			case .some(.some(let next)):
				lyrics = next
				trackIdentity = identity
				isWaitingForLyrics = false
				reported = nil
			case .none:
				isWaitingForLyrics = true
			}
		} else {
			isWaitingForLyrics = false
		}
		isPaused = !state.isPlaying
		sync()
	}

	// MARK: Private

	private func end() {
		stop()
		onEnd()
	}

	/// Reports the line at Spotify's position and schedules the wake for the next one.
	/// - Parameter floor: the time a line wake was due, so a timer firing a hair early still
	///   moves on. A position well before it (a seek back) wins.
	private func sync(atLeast floor: TimeInterval? = nil) {
		lineWake?.cancel()
		lineWake = nil
		guard isStarted else {
			return
		}
		guard !isWaitingForLyrics else {
			report(nil)
			return
		}
		var position = source.position(at: now())
		if let floor, position < floor, floor - position < LyricsPlayback.earlyWakeSlack {
			position = floor
		}
		report(lyrics.index(at: position))
		guard !isPaused, let next = lyrics.nextTime(after: position) else {
			return
		}
		let delay = max(1, Int(((next - position) * 1000).rounded(.up)))
		lineWake = scheduler.after(delay) { [weak self] in
			self?.sync(atLeast: next)
		}
	}

	private func report(_ index: Int?) {
		if case .some(let last) = reported, last == index {
			return
		}
		reported = .some(index)
		onLine(index)
	}

	private func scheduleResync() {
		resyncTick = scheduler.after(LyricsPlayback.resyncMs) { [weak self] in
			guard let self, self.isStarted else {
				return
			}
			// The answer comes back through the source's observers (and `handle`); until
			// then the extrapolated position is used.
			self.source.refreshNow()
			// The re-read may have ended the lyrics already.
			guard self.isStarted else {
				return
			}
			self.scheduleResync()
			self.sync()
		}
	}

}
