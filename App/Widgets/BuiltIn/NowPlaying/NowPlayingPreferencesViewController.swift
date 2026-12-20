//
//  NowPlayingPreferencesViewController.swift
//  Touchbar Customizations
//
//  Now Playing's preferences pane: one switch for Spotify album covers, the app's only
//  network use. Off by default. Turning it off clears the covers kept in memory and
//  hides the cover on the row.
//

import AppKit
import PockKit

final class NowPlayingPreferencesViewController: NSViewController, PKWidgetPreference {

	static var nibName: NSNib.Name {
		return "NowPlayingPreferences"
	}

	/// Set before the view loads to inject others.
	var fetcher: CoverFetching = SpotifyArtworkFetcher.shared
	var notificationCenter: NotificationCenter = .default

	let coversSwitch = PixelSwitch()
	let titleLabel = NSTextField(labelWithString: "SHOW SPOTIFY ALBUM COVERS")
	let noteLabel = NSTextField(wrappingLabelWithString: "Downloads the cover from Spotify (i.scdn.co) when the track changes.")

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

		let root = NSView()
		for view in [coversSwitch, titleLabel, noteLabel] as [NSView] {
			view.translatesAutoresizingMaskIntoConstraints = false
			root.addSubview(view)
		}
		NSLayoutConstraint.activate([
			root.widthAnchor.constraint(greaterThanOrEqualToConstant: 360),
			root.heightAnchor.constraint(greaterThanOrEqualToConstant: 80),
			coversSwitch.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
			coversSwitch.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
			coversSwitch.widthAnchor.constraint(equalToConstant: coversSwitch.intrinsicContentSize.width),
			coversSwitch.heightAnchor.constraint(equalToConstant: coversSwitch.intrinsicContentSize.height),
			titleLabel.leadingAnchor.constraint(equalTo: coversSwitch.trailingAnchor, constant: 12),
			titleLabel.centerYAnchor.constraint(equalTo: coversSwitch.centerYAnchor),
			titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -8),
			noteLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
			noteLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
			noteLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -8)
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

	func reset() {
		setCoversEnabled(false)
	}

	@objc private func switchChanged() {
		setCoversEnabled(coversSwitch.isOn)
	}

}
