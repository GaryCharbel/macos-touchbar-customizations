//
//  LyricsTouchBarController.swift
//  Touchbar Customizations
//
//  Takes over the whole bar with the lyrics view, pushed on the app's Touch Bar
//  navigation controller above the row (no new private API). Pops back to the row on
//  the cross, when the song stops or Spotify quits, and when the track changes to one
//  without lyrics. Main thread only.
//

import AppKit
import Combine
import PockKit

extension NSNotification.Name {
	/// `LyricsTouchBarController.current` changed (the lyrics opened or closed), on main.
	static let lyricsViewDidChange = NSNotification.Name("lyricsViewDidChange")
}

final class LyricsTouchBarController: PKTouchBarController {

	static let itemIdentifier = NSTouchBarItem.Identifier("com.garycharbel.touchbar-customizations.lyrics")

	/// The controller on screen, if any; the ♪ button and the lyrics switch find it here.
	static weak var current: LyricsTouchBarController? {
		didSet {
			if current !== oldValue {
				NotificationCenter.default.post(name: .lyricsViewDidChange, object: nil)
			}
		}
	}

	/// Asked when Spotify moves to another track: `.some(lyrics)` keeps the view up with
	/// them, `.some(nil)` (none) pops it, and `nil` (not known yet) blanks it until
	/// `lyricsDidResolve` gives the answer. Until a lookup is wired in, a new track pops.
	var lyricsForNewTrack: (NowPlayingTrack) -> Lyrics?? = { _ in .some(nil) }

	/// Set by `make`; nil only for a controller built some other way, which then does nothing.
	private(set) var lyricsView: LyricsView?
	private(set) var isRunning = false
	private var playback: LyricsPlayback?
	private var source: NowPlayingSourcing?
	private var subscription: AnyCancellable?

	/// A controller ready to push; nothing runs until `start()`.
	static func make(lyrics: Lyrics,
					 track: NowPlayingTrack,
					 source: NowPlayingSourcing,
					 scheduler: BuddyScheduling = TimerBuddyScheduler.makeDefault(),
					 activity: RowActivity = .shared,
					 reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
					 width: CGFloat = RowBudget.limit(Preferences[.layoutStyle])) -> LyricsTouchBarController {
		let controller = LyricsTouchBarController()
		controller.source = source
		let view = LyricsView(lyrics: lyrics, width: width, scheduler: scheduler, activity: activity,
							  reduceMotion: reduceMotion())
		view.onClose = { [weak controller] in
			controller?.dismiss()
		}
		controller.lyricsView = view
		controller.reduceMotion = reduceMotion
		controller.playback = LyricsPlayback(
			lyrics: lyrics,
			trackIdentity: TrackChangeDetector.identity(of: track),
			source: source,
			scheduler: scheduler,
			onLine: { [weak view] index in
				view?.show(lineIndex: index)
			},
			onEnd: { [weak controller] in
				controller?.dismiss()
			})
		return controller
	}

	/// Pushes the lyrics over the row and starts them. Replaces lyrics already up. Does
	/// nothing when the row isn't up (no Touch Bar, hidden, locked, or under XCTest).
	static func present(lyrics: Lyrics, track: NowPlayingTrack, source: NowPlayingSourcing) {
		current?.dismiss()
		let controller = make(lyrics: lyrics, track: track, source: source)
		controller.pushOnMainNavigationController()
		guard controller.isVisible else {
			return
		}
		controller.start()
		current = controller
	}

	private var reduceMotion: () -> Bool = { false }
	private var accessibilityObserver: NSObjectProtocol?

	deinit {
		subscription?.cancel()
		playback?.stop()
		lyricsView?.stop()
		if let accessibilityObserver {
			NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
		}
	}

	// MARK: Running

	/// Follows the source and starts the sync and the animation. Does nothing if running.
	func start() {
		guard !isRunning, let lyricsView, let playback, let source else {
			return
		}
		isRunning = true
		lyricsView.setPaused(!source.state.isPlaying)
		lyricsView.start()
		subscription = source.observe { [weak self] state in
			self?.handle(state)
		}
		accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
			forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
			DispatchQueue.main.async {
				guard let self else {
					return
				}
				self.lyricsView?.reduceMotion = self.reduceMotion()
			}
		}
		playback.start()
	}

	/// A lookup for the playing track answered after `lyricsForNewTrack` said "not known yet".
	func lyricsDidResolve(_ lyrics: Lyrics?, for track: NowPlayingTrack) {
		guard isRunning, let source, let playing = source.state.track,
			  TrackChangeDetector.identity(of: playing) == TrackChangeDetector.identity(of: track) else {
			return
		}
		apply(source.state, lyricsForNewTrack: .some(lyrics))
	}

	private func handle(_ state: NowPlayingState) {
		guard let playback else {
			return
		}
		var answer: Lyrics?? = nil
		if let track = state.track, TrackChangeDetector.identity(of: track) != playback.trackIdentity {
			answer = lyricsForNewTrack(track)
		}
		apply(state, lyricsForNewTrack: answer)
	}

	private func apply(_ state: NowPlayingState, lyricsForNewTrack answer: Lyrics??) {
		if case .some(.some(let lyrics)) = answer {
			lyricsView?.lyrics = lyrics
		}
		lyricsView?.setPaused(!state.isPlaying)
		playback?.handle(state, lyricsForNewTrack: answer)
	}

	/// Stops everything this controller runs. Safe to call more than once.
	private func tearDown() {
		isRunning = false
		subscription?.cancel()
		subscription = nil
		playback?.stop()
		lyricsView?.stop()
		if let accessibilityObserver {
			NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
		}
		accessibilityObserver = nil
		if LyricsTouchBarController.current === self {
			LyricsTouchBarController.current = nil
		}
	}

	// MARK: PKTouchBarController

	/// Pops back to the row (also reached when the navigation controller pops this one).
	override func dismiss() {
		tearDown()
		super.dismiss()
	}

	override func makeTouchBar() -> NSTouchBar? {
		let touchBar = NSTouchBar()
		touchBar.delegate = self
		touchBar.defaultItemIdentifiers = [LyricsTouchBarController.itemIdentifier]
		return touchBar
	}

	func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
		guard identifier == LyricsTouchBarController.itemIdentifier, let lyricsView else {
			return nil
		}
		let item = NSCustomTouchBarItem(identifier: identifier)
		item.view = lyricsView
		item.customizationLabel = "Lyrics"
		return item
	}

}
