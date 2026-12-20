//
//  TrackChangeDetector.swift
//  Touchbar Customizations
//
//  Decides when the playing track changed, so the buddy hops once per track.
//

import Foundation

struct TrackChangeDetector {

	/// Changes closer together than this are ignored (Spotify posts several during a skip).
	static let debounce: TimeInterval = 1.0

	private var lastIdentity: String?
	private var lastChange: TimeInterval?

	/// A track's identity: its id, or title + artist + album when it has none.
	static func identity(of track: NowPlayingTrack) -> String {
		if !track.id.isEmpty {
			return "id:" + track.id
		}
		return ["meta", track.title, track.artist, track.album].joined(separator: "\u{1f}")
	}

	/// True when `track` is a new track. Nothing playing is never a change, and the
	/// track after it always is (unless it comes within the debounce).
	/// - Parameter time: seconds on a monotonic clock.
	mutating func observe(_ track: NowPlayingTrack?, at time: TimeInterval) -> Bool {
		guard let track else {
			lastIdentity = nil
			return false
		}
		let identity = TrackChangeDetector.identity(of: track)
		guard identity != lastIdentity else {
			return false
		}
		if let lastChange, time - lastChange < TrackChangeDetector.debounce {
			// Not remembered: if this track settles, a later read reports it.
			return false
		}
		lastIdentity = identity
		lastChange = time
		return true
	}

}
