//
//  SpotifyScripting.swift
//  Touchbar Customizations
//
//  The calls the Now Playing source makes to Spotify, so tests can stand in for it.
//

import Foundation

/// Talks to Spotify. Called off the main thread, on the source's serial queue.
protocol SpotifyScripting: AnyObject {
	/// Whether Spotify runs now. Never launches it.
	func isRunning() -> Bool
	/// One read of the player. Throws an `NSError` whose code is the OSStatus.
	func readState() throws -> NowPlayingState
	func send(_ command: SpotifyCommand) throws
}

/// Never running, never sends anything: the app's Spotify under XCTest.
final class InertSpotifyScripting: SpotifyScripting {

	func isRunning() -> Bool {
		return false
	}

	func readState() throws -> NowPlayingState {
		return .unavailable
	}

	func send(_ command: SpotifyCommand) throws {}

}
