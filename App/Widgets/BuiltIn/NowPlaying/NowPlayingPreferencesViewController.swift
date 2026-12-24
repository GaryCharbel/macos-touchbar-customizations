//
//  NowPlayingPreferencesViewController.swift
//  Touchbar Customizations
//
//  Now Playing's preferences pane: two switches that reach the network, both off by
//  default. Spotify album covers: turning it off clears the covers kept in memory and
//  hides the cover on the row. Lyrics: turning it off clears the lyrics kept in memory;
//  the widget hides its ♪ button and closes the lyrics if they are open.
//

import AppKit
import PockKit

final class NowPlayingPreferencesViewController: NSViewController, PKWidgetPreference {

	static var nibName: NSNib.Name {
		return "NowPlayingPreferences"
	}

	/// Set before the view loads to inject others.
	var fetcher: CoverFetching = SpotifyArtworkFetcher.shared
	var lyricsFetcher: LyricsFetching = LyricsFetcher.shared
	var notificationCenter: NotificationCenter = .default

	let coversSwitch = PixelSwitch()
	let titleLabel = NSTextField(labelWithString: "SHOW SPOTIFY ALBUM COVERS")
	let noteLabel = NSTextField(wrappingLabelWithString: "Downloads the cover from Spotify (i.scdn.co) when the track changes.")
	let lyricsSwitch = PixelSwitch()
	let lyricsTitleLabel = NSTextField(labelWithString: "SHOW LYRICS (LOOKS THEM UP ONLINE)")
	let lyricsNoteLabel = NSTextField(wrappingLabelWithString: "Sends the song title, artist, album and length to lrclib.net.")

	// MARK: View

	override func loadView() {
		coversSwitch.target = self
		coversSwitch.action = #selector(switchChanged)
		coversSwitch.setAccessibilityLabel("Show Spotify album covers")
		coversSwitch.isOn = Preferences[.spotifyCoversEnabled]
		LookStyle.body(titleLabel)
		titleLabel.textColor = Palette.nearWhite.nsColor
		titleLabel.setAccessibilityElement(false)
		LookStyle.small(noteLabel)
		noteLabel.textColor = Palette.faceShade.nsColor
		lyricsSwitch.target = self
		lyricsSwitch.action = #selector(lyricsSwitchChanged)
		lyricsSwitch.setAccessibilityLabel("Show lyrics (looks them up online)")
		lyricsSwitch.isOn = Preferences[.nowPlayingLyricsEnabled]
		LookStyle.body(lyricsTitleLabel)
		lyricsTitleLabel.textColor = Palette.nearWhite.nsColor
		lyricsTitleLabel.setAccessibilityElement(false)
		LookStyle.small(lyricsNoteLabel)
		lyricsNoteLabel.textColor = Palette.faceShade.nsColor

		let root = NSView()
		for view in [coversSwitch, titleLabel, noteLabel, lyricsSwitch, lyricsTitleLabel, lyricsNoteLabel] as [NSView] {
			view.translatesAutoresizingMaskIntoConstraints = false
			root.addSubview(view)
		}
		NSLayoutConstraint.activate([
			root.widthAnchor.constraint(greaterThanOrEqualToConstant: 360),
			root.heightAnchor.constraint(greaterThanOrEqualToConstant: 150),
			coversSwitch.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
			coversSwitch.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
			coversSwitch.widthAnchor.constraint(equalToConstant: coversSwitch.intrinsicContentSize.width),
			coversSwitch.heightAnchor.constraint(equalToConstant: coversSwitch.intrinsicContentSize.height),
			titleLabel.leadingAnchor.constraint(equalTo: coversSwitch.trailingAnchor, constant: 12),
			titleLabel.centerYAnchor.constraint(equalTo: coversSwitch.centerYAnchor),
			titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -8),
			noteLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
			noteLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
			noteLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -8),
			lyricsSwitch.leadingAnchor.constraint(equalTo: coversSwitch.leadingAnchor),
			lyricsSwitch.topAnchor.constraint(equalTo: noteLabel.bottomAnchor, constant: 20),
			lyricsSwitch.widthAnchor.constraint(equalToConstant: lyricsSwitch.intrinsicContentSize.width),
			lyricsSwitch.heightAnchor.constraint(equalToConstant: lyricsSwitch.intrinsicContentSize.height),
			lyricsTitleLabel.leadingAnchor.constraint(equalTo: lyricsSwitch.trailingAnchor, constant: 12),
			lyricsTitleLabel.centerYAnchor.constraint(equalTo: lyricsSwitch.centerYAnchor),
			lyricsTitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -8),
			lyricsNoteLabel.leadingAnchor.constraint(equalTo: lyricsTitleLabel.leadingAnchor),
			lyricsNoteLabel.topAnchor.constraint(equalTo: lyricsTitleLabel.bottomAnchor, constant: 8),
			lyricsNoteLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -8),
			lyricsNoteLabel.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -12)
		])
		view = root
	}

	// MARK: Model

	/// Saves the switch; off also clears the in-memory covers. The widget hears about it.
	func setCoversEnabled(_ on: Bool) {
		Preferences[.spotifyCoversEnabled] = on
		if coversSwitch.isOn != on {
			coversSwitch.isOn = on
		}
		if !on {
			fetcher.clearCache()
		}
		notificationCenter.post(name: .spotifyCoversDidChange, object: nil)
	}

	/// Saves the lyrics switch; off also clears the lyrics kept in memory. The widget hears
	/// about it (and closes the lyrics if they are open).
	func setLyricsEnabled(_ on: Bool) {
		Preferences[.nowPlayingLyricsEnabled] = on
		if lyricsSwitch.isOn != on {
			lyricsSwitch.isOn = on
		}
		if !on {
			lyricsFetcher.clearCache()
		}
		notificationCenter.post(name: .nowPlayingLyricsDidChange, object: nil)
	}

	func reset() {
		setCoversEnabled(false)
		setLyricsEnabled(false)
	}

	@objc private func switchChanged() {
		setCoversEnabled(coversSwitch.isOn)
	}

	@objc private func lyricsSwitchChanged() {
		setLyricsEnabled(lyricsSwitch.isOn)
	}

}
