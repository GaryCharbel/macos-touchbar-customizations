//
//  NowPlayingTrack.swift
//  Touchbar Customizations
//
//  What Spotify is playing, as read through its scripting interface.
//

import Foundation

struct NowPlayingTrack: Equatable {
	/// Spotify's URI (`spotify:track:...`); may be empty for local files.
	let id: String
	let title: String
	let artist: String
	let album: String
	/// Carried as an opaque string and never loaded here.
	let artworkURL: String?
	/// Seconds.
	let duration: TimeInterval
	/// Seconds into the track when it was read.
	let position: TimeInterval
}

enum NowPlayingState: Equatable {
	/// Spotify isn't running, or didn't answer in a way that can be used.
	case unavailable
	/// The user refused (or hasn't allowed) Automation for Spotify.
	case notPermitted
	/// Spotify runs with nothing loaded.
	case stopped
	case paused(NowPlayingTrack)
	case playing(NowPlayingTrack)

	var track: NowPlayingTrack? {
		switch self {
		case .paused(let track), .playing(let track):
			return track
		case .unavailable, .notPermitted, .stopped:
			return nil
		}
	}

	var isPlaying: Bool {
		if case .playing = self {
			return true
		}
		return false
	}
}

enum SpotifyCommand: Equatable {
	case playPause, next, previous
}
